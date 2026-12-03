!@descr: the Cartesian calculator's device state (test only): the expanded references, the batch's slots and the pose evaluation's graph
! Every MLX handle of a cartft_calc lives here. A reference arrives as the padded weighted real cube (M, M, M), origin
! at voxel 1, is transformed with 1/box**3 and expanded to the full cube (E, E, E), E = M + 3, logical index q of
! -(M/2+1) .. M/2+1 at q + M/2 + 2, by gathers of period M with the Friedel mate's conjugate where the first index is
! negative: a tap needs no wrap and no conjugate. The cubes are stacked into one flat bank at the first evaluation
! after a reference changed; the batch's slots and pixel table (h, k, multiplicity, shell) are uploaded whole.
module mlxf_toy_cartft_workspace
use, intrinsic :: iso_fortran_env,   only: int32, int64, real32, real64
use mlxf,                            only: mlx_array, mlx_from, mlx_to, mlx_eval, mlx_rfftn, mlx_take, mlx_slice, &
                                           mlx_concatenate, mlx_stack, mlx_astype, mlx_round, reshape, conjg, cos, sin, &
                                           cmplx, real, aimag, sum, sqrt, matmul, mlx_reciprocal, mlx_custom_kernel, &
                                           mlx_custom_kernel_spec, mlx_default_device, mlx_last_error, MLX_DTYPES, &
                                           MLX_DEVICES
use mlxf_test_defs,                  only: CARTFT_TILE_DEFAULT, CARTFT_PARTIALS, CARTFT_PIX_QUANTUM, CARTFT_FORMS, &
                                           CARTFT_FUSED_TG, CARTFT_FUSED_QUANTUM, CARTFT_PARTIALS_FUSED, &
                                           CARTFT_FUSED_COMPENSATED, cartft_eval_entries, cartft_fused_launch
use mlxf_toy_device_work,            only: device_work
use mlxf_toy_cartft_workspace_fused, only: cartft_fused_spec, cartft_fused_evaluate, polar_cut_spec
implicit none

public :: cartft_workspace, cartft_kernel_source_available
private

real(real64), parameter :: TWOPI       = 2._real64 * acos(-1._real64)
! the sums of one entry: the Euclidean objective's; the correlation's (27 residual sums, the model's power and its
! scale)
integer,      parameter :: NSUM_EUCLID = 23
integer,      parameter :: NSUM_CC     = 29
! the fused form's kernel objects held at once (one per launch shape), and a Metal threadgroup's largest size
integer,      parameter :: KMAX        = 64
integer,      parameter :: TG_MAX      = 1024
! the polar cut's threads a threadgroup
integer,      parameter :: CUT_TG      = 64

! one calculator's device state: the box, the padded box m and the expanded side e; per reference its cube and
! whether it is set, the bank of the set cubes (flat) with each reference's offset in it; the batch: its pixels,
! slots and shells, the slots (observed, transfer: (npix, nslots)), the table (4, npix) and the shells'
! membership (nshell, npix); the evaluation's form, the graph's entries per tile and partials per sum, the fused
! launch's threads per group, entry quantum, partials (1 or 0 for one per SIMD group) and compensation, and
! refuse_kernels the fallback's test (a source MLX refuses at lazy compilation); the fused
! kernel objects with the launch each was built for (rounded entries, threads, partials, compensation, objective,
! pixels), how many were built and the seconds of their first evaluations; the entries evaluated and the launches,
! the seconds of the uploads, the evaluations and the copies; the reason of the last refusal or failure
type, extends(device_work) :: cartft_workspace
    private
    integer                       :: box      = 0
    integer                       :: m        = 0
    integer                       :: e        = 0
    integer                       :: npix     = 0
    integer                       :: nslots   = 0
    integer                       :: nshell   = 0
    integer                       :: tile     = CARTFT_TILE_DEFAULT
    integer                       :: blocks   = CARTFT_PARTIALS
    integer                       :: form     = CARTFT_FORMS%graph
    integer                       :: tg       = CARTFT_FUSED_TG
    integer                       :: quantum  = CARTFT_FUSED_QUANTUM
    integer                       :: fparts   = CARTFT_PARTIALS_FUSED
    logical                       :: comp     = CARTFT_FUSED_COMPENSATED
    logical                       :: refuse_kernels = .false.
    integer                       :: nkern    = 0
    integer                       :: nbuilt   = 0
    integer                       :: kconf(6, KMAX) = 0
    real(real64)                  :: kern_s   = 0._real64
    logical                       :: l_bank   = .false.
    logical                       :: l_ptcls  = .false.
    integer(int64)                :: counts(2) = 0_int64
    real(real64)                  :: stage_s(3) = 0._real64
    logical,          allocatable :: l_cube(:)
    integer,          allocatable :: bank_pos(:)
    type(mlx_array),  allocatable :: cubes(:)
    type(mlx_array)               :: bank
    type(mlx_array)               :: observed
    type(mlx_array)               :: transfer
    type(mlx_array)               :: table
    type(mlx_array)               :: member
    type(mlx_custom_kernel)       :: kern(KMAX)
    type(mlx_custom_kernel)       :: cut_kern
    integer                       :: cut_conf(4) = 0
    logical                       :: cut_refuse  = .false.
    logical                       :: cut_failed  = .false.
    character(len=:), allocatable :: msg
  contains
    procedure :: new_refs
    procedure :: set_ref
    procedure :: upload
    procedure :: evaluate
    procedure :: gather_batch
    procedure :: cut_fused
    procedure :: set_cut_refusal
    procedure :: predict
    procedure :: set_tile
    procedure :: set_form
    procedure :: set_kernel
    procedure :: get_kernels
    procedure :: get_form
    procedure :: get_counts
    procedure :: get_seconds
    procedure :: message
    procedure :: kill
    final     :: cartft_workspace_final
end type cartft_workspace

contains

    ! nref empty reference slots of a box (the bank and the batch released)
    subroutine new_refs( self, box, nref )
        class(cartft_workspace), intent(inout) :: self
        integer,                 intent(in)    :: box, nref
        call self%kill()
        self%box = box
        self%m   = 2 * box
        self%e   = self%m + 3
        allocate(self%cubes(nref), self%l_cube(nref), self%bank_pos(nref))
        self%l_cube   = .false.
        self%bank_pos = 0
    end subroutine new_refs

    ! reference iref from the padded weighted real cube rpad (M, M, M): transformed, scaled, expanded, evaluated
    subroutine set_ref( self, iref, rpad, status )
        class(cartft_workspace), intent(inout) :: self
        integer,                 intent(in)    :: iref
        real(real32),            intent(in)    :: rpad(:,:,:)
        integer,                 intent(out)   :: status
        type(mlx_array) :: x, ft, cube
        real(real32)    :: scale
        status   = 1
        self%msg = ''
        if( iref < 1 .or. iref > size(self%cubes) .or. any(shape(rpad) /= self%m) )then
            self%msg = 'cartft_calc%set_ref: refused: the reference or its padded cube does not fit the calculator'
            return
        endif
        scale = 1._real32 / real(self%box**3, real32)
        x     = mlx_from(rpad)
        ft    = mlx_rfftn(x) * scale
        call expand(self, ft, cube)
        call mlx_eval(cube, status=status)
        if( status /= 0 )then
            self%msg = 'cartft_calc%set_ref: the expanded reference could not be evaluated'
            return
        endif
        self%cubes(iref)  = cube
        self%l_cube(iref) = .true.
        self%l_bank       = .false.
    end subroutine set_ref

    ! the full cube of side e from the half spectrum f (M/2+1, M, M), by gathers along each dimension
    subroutine expand( self, f, cube )
        class(cartft_workspace), intent(in)  :: self
        type(mlx_array),         intent(in)  :: f
        type(mlx_array),         intent(out) :: cube
        integer(int32), allocatable :: rpos(:), rneg(:), kpos(:), kneg(:), perm(:)
        type(mlx_array)             :: apos, aneg, both(2), rows
        integer                     :: q, qp, npos, nneg, l
        allocate(rpos(self%e), rneg(self%e), kpos(self%e), kneg(self%e), perm(self%e))
        l    = self%m / 2 + 1
        npos = 0
        nneg = 0
        do q = -l, l
            ! every dimension has period M; a negative first index reads the mate's conjugate
            qp = modulo(q + self%m / 2, self%m) - self%m / 2
            if( qp >= 0 )then
                npos       = npos + 1
                rpos(npos) = int(1 + qp, int32)
                perm(q + l + 1) = int(npos, int32)
            else
                nneg       = nneg + 1
                rneg(nneg) = int(1 - qp, int32)
                perm(q + l + 1) = -int(nneg, int32)
            endif
            kpos(q + l + 1) = int(1 + modulo(qp, self%m), int32)
            kneg(q + l + 1) = int(1 + modulo(-qp, self%m), int32)
        end do
        do q = 1, self%e
            if( perm(q) < 0 ) perm(q) = int(npos, int32) - perm(q)
        end do
        apos    = mlx_take(f, mlx_from(rpos(1:npos)), dim=1)
        apos    = mlx_take(apos, mlx_from(kpos), dim=2)
        both(1) = mlx_take(apos, mlx_from(kpos), dim=3)
        aneg    = mlx_take(f, mlx_from(rneg(1:nneg)), dim=1)
        aneg    = mlx_take(aneg, mlx_from(kneg), dim=2)
        both(2) = conjg(mlx_take(aneg, mlx_from(kneg), dim=3))
        rows    = mlx_concatenate(both, dim=1)
        cube    = mlx_take(rows, mlx_from(perm), dim=1)
    end subroutine expand

    ! the bank of the set cubes, flat, when a reference changed since it was made
    subroutine ensure_bank( self, status )
        class(cartft_workspace), intent(inout) :: self
        integer,                 intent(out)   :: status
        type(mlx_array), allocatable :: flats(:)
        integer                      :: i, j, n3
        status = 0
        if( self%l_bank ) return
        status = 1
        n3     = self%e**3
        if( count(self%l_cube) == 0 )then
            self%msg = 'cartft_calc: refused: no reference is set (set_ref)'
            return
        endif
        if( real(n3, real64) * real(count(self%l_cube), real64) >= real(huge(1_int32), real64) )then
            self%msg = 'cartft_calc: refused: the bank of references is beyond 32-bit positions'
            return
        endif
        call self%bank%kill()
        allocate(flats(count(self%l_cube)))
        j = 0
        do i = 1, size(self%cubes)
            if( .not. self%l_cube(i) ) cycle
            j = j + 1
            flats(j)         = reshape(self%cubes(i), [n3])
            self%bank_pos(i) = (j - 1) * n3
        end do
        if( j == 1 )then
            self%bank = flats(1)
        else
            self%bank = mlx_concatenate(flats, dim=1)
        endif
        call mlx_eval(self%bank, status=status)
        if( status /= 0 )then
            self%msg = 'cartft_calc: the bank of references could not be evaluated'
            return
        endif
        self%l_bank = .true.
    end subroutine ensure_bank

    ! the batch's slots observed and transfer (npix, nslots) and its pixel table (4, npix): h, k, the multiplicity
    ! and the shell's index in the band (0 for a padding pixel)
    subroutine upload( self, observed, transfer, table, status )
        class(cartft_workspace), intent(inout) :: self
        complex(real32),         intent(in)    :: observed(:,:)
        real(real32),            intent(in)    :: transfer(:,:), table(:,:)
        integer,                 intent(out)   :: status
        real(real32), allocatable :: member(:,:)
        integer                   :: p, s
        integer(int64)            :: t0
        call system_clock(t0)
        self%msg     = ''
        self%l_ptcls = .false.
        self%npix    = size(table, 2)
        self%nslots  = size(observed, 2)
        self%nshell  = max(1, nint(maxval(table(4, :))))
        allocate(member(self%nshell, self%npix), source=0._real32)
        do p = 1, self%npix
            s = nint(table(4, p))
            if( s > 0 ) member(s, p) = 1._real32
        end do
        self%observed = mlx_from(observed)
        self%transfer = mlx_from(transfer)
        self%table    = mlx_from(table)
        self%member   = mlx_from(member)
        call mlx_eval(self%observed, status=status)
        if( status == 0 ) call mlx_eval(self%transfer, status=status)
        if( status == 0 ) call mlx_eval(self%table, status=status)
        if( status == 0 ) call mlx_eval(self%member, status=status)
        if( status /= 0 )then
            self%msg = 'cartft_calc: the batch could not be uploaded'
            return
        endif
        self%l_ptcls = .true.
        self%stage_s(1) = self%stage_s(1) + seconds_since(t0)
    end subroutine upload

    ! the partials (nsum, P, n) of the entries' sums, or with ent%shells the residual's power by shell (nshell, 1, n),
    ! tile by tile of entries; the host waits once per tile
    subroutine evaluate( self, ent, partials, status )
        class(cartft_workspace),   intent(inout) :: self
        type(cartft_eval_entries), intent(in)    :: ent
        real(real32), allocatable, intent(out)   :: partials(:,:,:)
        integer,                   intent(out)   :: status
        real(real32), allocatable :: buf(:,:,:)
        type(mlx_array)           :: r
        integer(int64)            :: c0
        integer                   :: n, nsum, np, t0, tn
        status   = 1
        self%msg = ''
        if( .not. self%l_ptcls )then
            self%msg = 'cartft_calc: refused: no batch is uploaded (set_ptcl)'
            return
        endif
        call ensure_bank(self, status)
        if( status /= 0 ) return
        status = 1
        n = size(ent%slot)
        if( ent%shells )then
            nsum = self%nshell
            np   = 1
        else
            nsum = merge(NSUM_EUCLID, NSUM_CC, ent%euclid)
            np   = self%blocks
        endif
        if( self%form == CARTFT_FORMS%fused .and. .not. ent%shells )then
            call fused_evaluate(self, ent, partials, status)
            ! a kernel MLX refuses leaves the graph form, which evaluates the entries below
            if( self%form == CARTFT_FORMS%fused ) return
        endif
        allocate(partials(nsum, np, n))
        do t0 = 1, n, self%tile
            call system_clock(c0)
            tn = min(self%tile, n - t0 + 1)
            r  = tile_graph(self, ent, t0, tn)
            call mlx_eval(r, status=status)
            self%stage_s(2) = self%stage_s(2) + seconds_since(c0)
            if( status /= 0 )then
                self%msg = 'cartft_calc: the evaluation of a tile failed'
                return
            endif
            call system_clock(c0)
            allocate(buf(nsum, np, tn))
            call mlx_to(buf, r, status=status)
            self%stage_s(3) = self%stage_s(3) + seconds_since(c0)
            if( status /= 0 )then
                self%msg = 'cartft_calc: the partials could not be copied'
                return
            endif
            partials(:, :, t0:t0+tn-1) = buf
            deallocate(buf)
            self%counts(2) = self%counts(2) + 1_int64
        end do
        self%counts(1) = self%counts(1) + int(n, int64)
    end subroutine evaluate

    ! the Cartesian references of entries refs (reference slots) gathered at positions loc (3, np, tn) in native lattice
    ! units: the value (np, tn) then its three derivatives, at the padded coordinates and scaled back by the padding
    subroutine gather_batch( self, loc, refs, gv, status )
        class(cartft_workspace), intent(inout) :: self
        type(mlx_array),         intent(in)    :: loc
        integer,                 intent(in)    :: refs(:)
        type(mlx_array),         intent(out)   :: gv(4)
        integer,                 intent(out)   :: status
        type(mlx_array) :: padded, rb, v, dv(3)
        integer(int32)  :: b(size(refs))
        real(real32)    :: padf
        integer         :: i, a
        status   = 1
        self%msg = ''
        if( any(refs < 1) .or. any(refs > size(self%cubes)) )then
            self%msg = 'cartft_calc: refused: a reference slot of the batch is outside the calculator'
            return
        endif
        if( .not. all(self%l_cube(refs)) )then
            self%msg = 'cartft_calc: refused: a reference of the batch is not set'
            return
        endif
        call ensure_bank(self, status)
        if( status /= 0 ) return
        padf = real(self%m, real32) / real(self%box, real32)
        do i = 1, size(refs)
            b(i) = int(self%bank_pos(refs(i)), int32)
        end do
        rb     = mlx_from(b)
        padded = loc * padf
        call gather(self, padded, rb, v, dv)
        gv(1) = v
        do a = 1, 3
            gv(a + 1) = dv(a) * padf
        end do
    end subroutine gather_batch

    ! whether the polar cut's kernel is built from a source MLX refuses (the fallback's test); the kernel held and its
    ! failure are dropped
    subroutine set_cut_refusal( self, refuse )
        class(cartft_workspace), intent(inout) :: self
        logical,                 intent(in)    :: refuse
        if( refuse .neqv. self%cut_refuse )then
            call self%cut_kern%kill()
            self%cut_conf   = 0
            self%cut_failed = .false.
        endif
        self%cut_refuse = refuse
    end subroutine set_cut_refusal

    ! the polar sections of the entries by the cut kernel in one launch: inp the frames' rows (15, tile), the samples'
    ! two coordinates (ns each), refs the entries' reference slots; sd the section and its two tilt derivatives (ns, tile)
    ! on the device; a refusal (off the GPU, a source MLX refuses) leaves status nonzero with the reason in message. A
    ! kernel that failed to run is refused again for its shape without another build: MLX keeps no failed compilation,
    ! and each new try compiles the source again (about a second through NVRTC)
    subroutine cut_fused( self, inp, refs, sd, status )
        class(cartft_workspace), intent(inout) :: self
        type(mlx_array),         intent(in)    :: inp(3)
        integer,                 intent(in)    :: refs(:)
        type(mlx_array),         intent(out)   :: sd(3)
        integer,                 intent(out)   :: status
        type(mlx_custom_kernel_spec) :: kspec
        type(mlx_array)              :: ins(7)
        type(mlx_array), allocatable :: outs(:)
        integer(int32)               :: b(size(refs))
        integer                      :: i, ns, tile, conf(4)
        integer, allocatable         :: sh(:)
        status   = 1
        self%msg = ''
        if( mlx_default_device() /= MLX_DEVICES%gpu )then
            self%msg = 'cartft_calc: refused: the fused cut runs on the GPU only'
            return
        endif
        if( any(refs < 1) .or. any(refs > size(self%cubes)) )then
            self%msg = 'cartft_calc: refused: a reference slot of the batch is outside the calculator'
            return
        endif
        call ensure_bank(self, status)
        if( status /= 0 ) return
        status = 1
        sh   = inp(2)%shape()
        ns   = sh(1)
        tile = size(refs)
        conf = [ns, self%e, self%m / 2, tile]
        if( any(conf /= self%cut_conf) )then
            call self%cut_kern%kill()
            kspec = polar_cut_spec(ns, self%e, self%m / 2, CUT_TG, tile)
            if( self%cut_refuse )then
                kspec%source      = 'mlxf_forced_kernel_refusal;'
                kspec%cuda_source = kspec%source
            endif
            call self%cut_kern%new(kspec, status=i)
            if( i /= 0 )then
                self%msg = 'cartft_calc: the fused cut could not be built'
                return
            endif
            self%cut_conf   = conf
            self%cut_failed = .false.
        endif
        if( self%cut_failed )then
            self%msg = 'cartft_calc: the fused cut failed to run'
            return
        endif
        do i = 1, tile
            b(i) = int(self%bank_pos(refs(i)), int32)
        end do
        ins(1) = self%bank
        ins(2) = inp(1)
        ins(3) = mlx_from(b)
        ins(4) = inp(2)
        ins(5) = inp(3)
        ins(6) = mlx_from([real(self%m, real32) / real(self%box, real32)])
        ins(7) = mlx_from([int(tile, int32)])
        call self%cut_kern%apply(ins, outs, status)
        if( status == 0 ) call mlx_eval(outs, status=status)
        if( status /= 0 )then
            self%msg = 'cartft_calc: the fused cut failed to run'
            self%cut_failed = .true.
            return
        endif
        sd(1) = outs(1)
        sd(2) = outs(2)
        sd(3) = outs(3)
    end subroutine cut_fused

    ! the entries' partials by the fused kernel of their launch, built on the first launch of its shape (the count
    ! rounded up to the entry quantum): the inputs are the resident arrays and the entries' rows, slots and offsets
    subroutine fused_evaluate( self, ent, partials, status )
        class(cartft_workspace),   intent(inout) :: self
        type(cartft_eval_entries), intent(in)    :: ent
        real(real32), allocatable, intent(out)   :: partials(:,:,:)
        integer,                   intent(out)   :: status
        type(cartft_fused_launch) :: launch
        type(mlx_array)           :: ins(9)
        integer(int32)            :: sl(size(ent%slot)), rb(size(ent%slot))
        integer(int64)            :: c0
        integer                   :: i, k
        logical                   :: fresh
        status = 1
        if( mlx_default_device() /= MLX_DEVICES%gpu )then
            self%msg = 'cartft_calc: refused: the fused form runs on the GPU only'
            return
        endif
        call system_clock(c0)
        launch%npix        = self%npix
        launch%e           = self%e
        launch%off         = self%m / 2
        launch%box         = self%box
        launch%tg          = self%tg
        launch%nsg         = self%tg / 32
        launch%euclid      = ent%euclid
        launch%nsum        = merge(NSUM_EUCLID, NSUM_CC, ent%euclid)
        launch%partials    = self%fparts
        if( launch%partials == 0 ) launch%partials = launch%nsg
        launch%compensated = self%comp
        launch%n           = size(ent%slot)
        launch%nq          = self%quantum * ((launch%n + self%quantum - 1) / self%quantum)
        call kernel_for(self, launch, k, fresh)
        if( k == 0 ) return
        do i = 1, launch%n
            sl(i) = int(ent%slot(i) - 1, int32)
            rb(i) = int(self%bank_pos(ent%ref(i)), int32)
        end do
        ins(1) = self%bank
        ins(2) = self%observed
        ins(3) = self%transfer
        ins(4) = self%table
        ins(5) = mlx_from(ent%rows)
        ins(6) = mlx_from(sl)
        ins(7) = mlx_from(rb)
        ins(8) = mlx_from([int(launch%n, int32)])
        ins(9) = mlx_from([real(TWOPI / real(self%box, real64), real32)])
        call cartft_fused_evaluate(self%kern(k), ins, launch, partials, status)
        if( status /= 0 )then
            call fallback_to_graph(self)
            return
        endif
        if( fresh )then
            self%nbuilt = self%nbuilt + 1
            self%kern_s = self%kern_s + seconds_since(c0)
        endif
        self%stage_s(2) = self%stage_s(2) + seconds_since(c0)
        self%counts     = self%counts + [int(launch%n, int64), 1_int64]
    end subroutine fused_evaluate

    ! the kernel object of a launch's shape, built (fresh) when none is held; k = 0 with a message when the cache is
    ! full or the build fails
    subroutine kernel_for( self, launch, k, fresh )
        class(cartft_workspace),   intent(inout) :: self
        type(cartft_fused_launch), intent(in)    :: launch
        integer,                   intent(out)   :: k
        logical,                   intent(out)   :: fresh
        type(mlx_custom_kernel_spec) :: kspec
        integer                      :: conf(6), i, st
        conf  = [launch%nq, launch%tg, launch%partials, merge(1, 0, launch%compensated), merge(1, 0, launch%euclid), &
                 &launch%npix]
        fresh = .false.
        do i = 1, self%nkern
            if( all(self%kconf(:, i) == conf) )then
                k = i
                return
            endif
        end do
        k = 0
        if( self%nkern == KMAX )then
            self%msg = 'cartft_calc: refused: the fused form holds its most kernel objects; set_eval_kernel resets them'
            return
        endif
        kspec = cartft_fused_spec(launch)
        ! The object can be constructed, but its source is refused when MLX compiles it at evaluation.
        if( self%refuse_kernels )then
            kspec%source      = 'mlxf_forced_kernel_refusal;'
            kspec%cuda_source = kspec%source
        endif
        call self%kern(self%nkern + 1)%new(kspec, status=st)
        if( st /= 0 )then
            call fallback_to_graph(self)
            return
        endif
        self%nkern = self%nkern + 1
        self%kconf(:, self%nkern) = conf
        k     = self%nkern
        fresh = .true.
    end subroutine kernel_for

    ! MLX can refuse a kernel at construction or at its lazy compilation/evaluation. Report the reason before
    ! releasing the failed cache; the caller continues with the graph and later calls stay on that route.
    subroutine fallback_to_graph( self )
        class(cartft_workspace), intent(inout) :: self
        write(*,'(a)') 'cartft_calc: the fused kernel is refused ('//mlx_last_error()//'); the graph form evaluates'
        call kill_kernels(self)
        self%form = CARTFT_FORMS%graph
    end subroutine fallback_to_graph

    ! the evaluation's form (CARTFT_FORMS): the graph, or the fused kernel (GPU only); with refuse the fused kernels
    ! have invalid source, which MLX refuses at evaluation, so that the graph evaluates (the fallback's test)
    subroutine set_form( self, form, refuse )
        class(cartft_workspace), intent(inout) :: self
        integer,                 intent(in)    :: form
        logical,       optional, intent(in)    :: refuse
        integer :: dev
        logical :: l_refuse
        self%msg = ''
        dev      = mlx_default_device()
        if( form /= CARTFT_FORMS%graph .and. form /= CARTFT_FORMS%fused )then
            self%msg = 'cartft_calc%set_eval_form: refused: the form is one of CARTFT_FORMS'
        else if( form == CARTFT_FORMS%fused .and. dev /= MLX_DEVICES%gpu )then
            self%msg = 'cartft_calc%set_eval_form: refused: the fused form runs on the GPU only'
        else
            self%form = form
            l_refuse  = .false.
            if( present(refuse) ) l_refuse = refuse
            ! the kernel objects held were built under the other setting
            if( l_refuse .neqv. self%refuse_kernels ) call kill_kernels(self)
            self%refuse_kernels = l_refuse
        endif
    end subroutine set_form

    ! whether the fused kernel has source for this MLX backend; compilation happens at the actual evaluation
    logical function cartft_kernel_source_available()
        type(cartft_fused_launch) :: launch
        type(mlx_custom_kernel)   :: k
        integer                   :: st
        launch = cartft_fused_launch(npix=1, e=1, off=0, box=1, tg=32, nsg=1, euclid=.true., nsum=NSUM_EUCLID, &
            &partials=1, compensated=.true., n=1, nq=1)
        call k%new(cartft_fused_spec(launch), status=st)
        cartft_kernel_source_available = st == 0
        call k%kill()
    end function cartft_kernel_source_available

    ! the fused launch: threads per threadgroup (a multiple of 32), the entry quantum, the partials (1, or 0 for one
    ! per SIMD group) and the compensation of each thread's partial; the kernel objects held are released
    subroutine set_kernel( self, tg, quantum, partials, compensated )
        class(cartft_workspace), intent(inout) :: self
        integer,                 intent(in)    :: tg, quantum, partials
        logical,                 intent(in)    :: compensated
        self%msg = ''
        if( tg < 32 .or. tg > TG_MAX .or. modulo(tg, 32) /= 0 .or. quantum < 1 .or. (partials /= 0 .and. partials /= 1) )then
            self%msg = 'cartft_calc%set_eval_kernel: refused: threads a multiple of 32 up to 1024, a positive quantum, '// &
                       &'partials 1 or 0'
            return
        endif
        call kill_kernels(self)
        self%tg      = tg
        self%quantum = quantum
        self%fparts  = partials
        self%comp    = compensated
    end subroutine set_kernel

    ! the selected route, including a graph fallback after a refused kernel
    pure function get_form( self ) result(form)
        class(cartft_workspace), intent(in) :: self
        integer :: form
        form = self%form
    end function get_form

    ! the fused kernels successfully evaluated since new and the seconds of their first evaluations
    pure function get_kernels( self ) result(k)
        class(cartft_workspace), intent(in) :: self
        real(real64) :: k(2)
        k = [real(self%nbuilt, real64), self%kern_s]
    end function get_kernels

    subroutine kill_kernels( self )
        class(cartft_workspace), intent(inout) :: self
        integer :: i
        do i = 1, self%nkern
            call self%kern(i)%kill()
        end do
        self%nkern = 0
        self%kconf = 0
    end subroutine kill_kernels

    ! the gathered value v (np, tn) and its three derivatives dv at the padded coordinates loc (3, np, tn) of the
    ! references at bank offsets rbase (tn): per axis the nearest point and the quadratic B-spline's weights and
    ! slopes at the offset t, 27 positions, one gather
    subroutine gather( self, loc, rbase, v, dv )
        class(cartft_workspace), intent(in)  :: self
        type(mlx_array),         intent(in)  :: loc, rbase
        type(mlx_array),         intent(out) :: v, dv(3)
        type(mlx_array)      :: mr, t, tm, tp, parts(3), wst, sst, wx, wy, wz, sx, sy, sz, w27, base, bx, by, bz
        type(mlx_array)      :: pos, g, ee
        integer, allocatable :: shp(:)
        integer              :: np, tn
        shp = loc%shape()
        np  = shp(2)
        tn  = shp(3)
        mr  = mlx_round(loc)
        t   = loc - mr
        tm  = t - 0.5_real32
        tp  = t + 0.5_real32
        parts(1) = tm * tm * 0.5_real32
        parts(2) = 0.75_real32 - t * t
        parts(3) = tp * tp * 0.5_real32
        wst = mlx_stack(parts, dim=1)
        parts(1) = tm
        parts(2) = t * (-2._real32)
        parts(3) = tp
        sst = mlx_stack(parts, dim=1)
        wx  = reshape(mlx_slice(wst, 2, 1, 1), [3, 1, 1, np, tn])
        wy  = reshape(mlx_slice(wst, 2, 2, 2), [1, 3, 1, np, tn])
        wz  = reshape(mlx_slice(wst, 2, 3, 3), [1, 1, 3, np, tn])
        sx  = reshape(mlx_slice(sst, 2, 1, 1), [3, 1, 1, np, tn])
        sy  = reshape(mlx_slice(sst, 2, 2, 2), [1, 3, 1, np, tn])
        sz  = reshape(mlx_slice(sst, 2, 3, 3), [1, 1, 3, np, tn])
        w27 = reshape(wx * wy * wz, [27, np, tn])
        ! the 0-based index of the tap below the nearest point m is m - 1 + M/2 + 1
        base = mlx_astype(mr, MLX_DTYPES%int32) + mlx_from([int(self%m / 2, int32)])
        bx   = reshape(mlx_slice(base, 1, 1, 1), [1, 1, 1, np, tn]) + &
               &mlx_from(reshape([0_int32, 1_int32, 2_int32], [3, 1, 1, 1, 1]))
        by   = reshape(mlx_slice(base, 1, 2, 2), [1, 1, 1, np, tn]) + &
               &mlx_from(reshape([0_int32, 1_int32, 2_int32], [1, 3, 1, 1, 1]))
        bz   = reshape(mlx_slice(base, 1, 3, 3), [1, 1, 1, np, tn]) + &
               &mlx_from(reshape([0_int32, 1_int32, 2_int32], [1, 1, 3, 1, 1]))
        ee   = mlx_from([int(self%e, int32)])
        pos  = reshape(bx + (by + bz * ee) * ee + reshape(rbase, [1, 1, 1, 1, tn]), [27, np, tn]) + &
               &mlx_from([1_int32])
        g     = mlx_take(self%bank, pos)
        v     = sum(g * w27, dim=1)
        dv(1) = sum(g * reshape(sx * wy * wz, [27, np, tn]), dim=1)
        dv(2) = sum(g * reshape(wx * sy * wz, [27, np, tn]), dim=1)
        dv(3) = sum(g * reshape(wx * wy * sz, [27, np, tn]), dim=1)
    end subroutine gather

    ! the bank offsets (tn) of entries t0 .. t0 + tn - 1
    function entry_bases( self, ent, t0, tn ) result(rb)
        class(cartft_workspace),   intent(in) :: self
        type(cartft_eval_entries), intent(in) :: ent
        integer,                   intent(in) :: t0, tn
        type(mlx_array) :: rb
        integer(int32)  :: b(tn)
        integer         :: i
        do i = 1, tn
            b(i) = int(self%bank_pos(ent%ref(t0 + i - 1)), int32)
        end do
        rb = mlx_from(b)
    end function entry_bases

    ! one tile's sums as partials (nsum, P, tn), or the residual's power by shell (nshell, 1, tn): the model
    ! M = phase transfer V, the rotation Jacobians phase transfer (dV x loc), the shift's frequencies, and per
    ! pixel the products whose sums SIMPLE's finalisers read, times the pixel's multiplicity. The correlation is
    ! SIMPLE's residual form: the model's power over the pixels first, the unit-norm model n = M / |M| (its scale
    ! in float32) and the residual r = n - X os with the entry's observation scale os; its sums, the model's power
    ! and the model's scale (as the first pixel's alone, unweighted)
    function tile_graph( self, ent, t0, tn ) result(r)
        class(cartft_workspace),   intent(in) :: self
        type(cartft_eval_entries), intent(in) :: ent
        integer,                   intent(in) :: t0, tn
        type(mlx_array)              :: r
        type(mlx_array)              :: rows, slots, hh, kk, r1, r2, loc, v, dv(3), arg, pc, ps, xo, tr, xr, xi, vr, vi
        type(mlx_array)              :: mr, mi, l(3), dr(3), di(3), cr, ci, jr(3), ji(3), fh, fk, fw, mult, m2, xmr, q
        type(mlx_array)              :: u(3), resr, resi, hes(15), s1, s2, pm, msc, osc, nr, ni, qr, first
        type(mlx_array), allocatable :: qs(:)
        integer(int32)               :: sl(tn)
        integer                      :: np, a, b, i, nq
        real(real32)                 :: fs, onehot(self%npix, 1)
        np   = self%npix
        fs   = real(TWOPI / real(self%box, real64), real32)
        rows = mlx_from(ent%rows(:, t0:t0+tn-1))
        do i = 1, tn
            sl(i) = int(ent%slot(t0 + i - 1), int32)
        end do
        slots = mlx_from(sl)
        hh    = reshape(mlx_slice(self%table, 1, 1, 1), [1, np, 1])
        kk    = reshape(mlx_slice(self%table, 1, 2, 2), [1, np, 1])
        r1    = reshape(mlx_slice(rows, 1, 1, 3), [3, 1, tn])
        r2    = reshape(mlx_slice(rows, 1, 4, 6), [3, 1, tn])
        loc   = hh * r1 + kk * r2
        call gather(self, loc, entry_bases(self, ent, t0, tn), v, dv)
        hh   = reshape(hh, [np, 1])
        kk   = reshape(kk, [np, 1])
        s1   = mlx_slice(rows, 1, 7, 7)
        s2   = mlx_slice(rows, 1, 8, 8)
        arg  = (hh * s1 + kk * s2) * fs
        xo   = mlx_take(self%observed, slots, dim=2)
        tr   = mlx_take(self%transfer, slots, dim=2)
        pc   = cos(arg) * tr
        ps   = sin(arg) * tr
        xr   = real(xo)
        xi   = aimag(xo)
        vr   = real(v)
        vi   = aimag(v)
        mr   = pc * vr - ps * vi
        mi   = pc * vi + ps * vr
        mult = reshape(mlx_slice(self%table, 1, 3, 3), [np, 1])
        if( ent%shells )then
            resr = mr - xr
            resi = mi - xi
            r    = matmul(self%member, (resr * resr + resi * resi) * mult)
            r    = reshape(r, [self%nshell, 1, tn])
            return
        endif
        do a = 1, 3
            l(a)  = reshape(mlx_slice(loc, 1, a, a), [np, tn])
            dr(a) = real(dv(a))
            di(a) = aimag(dv(a))
        end do
        ! the Jacobian of rotation component a: phase transfer (dV x loc)_a
        do a = 1, 3
            b     = modulo(a, 3) + 1
            i     = modulo(a + 1, 3) + 1
            cr    = dr(b) * l(i) - dr(i) * l(b)
            ci    = di(b) * l(i) - di(i) * l(b)
            jr(a) = pc * cr - ps * ci
            ji(a) = pc * ci + ps * cr
        end do
        fh  = hh * fs
        fk  = kk * fs
        fw  = fh * fh + fk * fk
        m2  = mr * mr + mi * mi
        xmr = xr * mr + xi * mi
        q   = xr * mi - xi * mr
        do a = 1, 3
            u(a) = jr(a) * mi - ji(a) * mr
        end do
        ! the 15 distinct entries of the matrix: its upper triangle row by row
        i = 0
        do a = 1, 3
            do b = a, 3
                i = i + 1
                hes(i) = jr(a) * jr(b) + ji(a) * ji(b)
            end do
            i = i + 1
            hes(i) = (fh * u(a)) * (-1._real32)
            i = i + 1
            hes(i) = (fk * u(a)) * (-1._real32)
        end do
        hes(13) = fh * fh * m2
        hes(14) = fh * fk * m2
        hes(15) = fk * fk * m2
        if( ent%euclid )then
            nq = NSUM_EUCLID
            allocate(qs(nq))
            resr  = mr - xr
            resi  = mi - xi
            qs(1) = resr * resr + resi * resi
            do a = 1, 3
                qs(1 + a) = jr(a) * resr + ji(a) * resi
            end do
            qs(5) = fh * q
            qs(6) = fk * q
            do i = 1, 15
                qs(6 + i) = hes(i)
            end do
            qs(22) = fw * m2
            qs(23) = fw * xmr
        else
            nq     = NSUM_CC
            allocate(qs(nq))
            pm     = reshape(sum(m2 * mult, dim=1), [1, tn])
            msc    = mlx_reciprocal(sqrt(pm))
            osc    = mlx_slice(rows, 1, 9, 9)
            nr     = msc * mr
            ni     = msc * mi
            resr   = nr - osc * xr
            resi   = ni - osc * xi
            qr     = resr * mi - resi * mr
            qs(1)  = resr * resr + resi * resi
            do a = 1, 3
                qs(1 + a) = jr(a) * resr + ji(a) * resi
                qs(6 + a) = jr(a) * nr + ji(a) * ni
            end do
            qs(5)  = (fh * qr) * (-1._real32)
            qs(6)  = (fk * qr) * (-1._real32)
            do i = 1, 15
                qs(9 + i) = hes(i)
            end do
            qs(25) = fw * m2
            qs(26) = fw * xmr
            qs(27) = resr * nr + resi * ni
            qs(28) = m2
            onehot = 0._real32
            onehot(1, 1) = 1._real32
            first  = mlx_from(onehot)
            qs(29) = msc * first
        endif
        ! every sum carries the pixel's multiplicity but the model's scale
        do i = 1, merge(nq, NSUM_CC - 1, ent%euclid)
            qs(i) = qs(i) * mult
        end do
        r = mlx_stack(qs, dim=1)
        r = sum(reshape(r, [nq, np / self%blocks, self%blocks, tn]), dim=2)
    end function tile_graph

    ! the unweighted prediction phase V of reference ent%ref(1) at the rows ent%rows(:, 1) on the pixels hk (2, n)
    subroutine predict( self, ent, hk, values, status )
        class(cartft_workspace),      intent(inout) :: self
        type(cartft_eval_entries),    intent(in)    :: ent
        real(real32),                 intent(in)    :: hk(:,:)
        complex(real32), allocatable, intent(out)   :: values(:)
        integer,                      intent(out)   :: status
        type(mlx_array) :: rows, hh, kk, r1, r2, loc, v, dv(3), arg, val
        integer         :: n
        real(real32)    :: fs
        status   = 1
        self%msg = ''
        call ensure_bank(self, status)
        if( status /= 0 ) return
        n    = size(hk, 2)
        fs   = real(TWOPI / real(self%box, real64), real32)
        rows = mlx_from(ent%rows(:, 1:1))
        hh   = mlx_from(reshape(hk(1, :), [1, n, 1]))
        kk   = mlx_from(reshape(hk(2, :), [1, n, 1]))
        r1   = reshape(mlx_slice(rows, 1, 1, 3), [3, 1, 1])
        r2   = reshape(mlx_slice(rows, 1, 4, 6), [3, 1, 1])
        loc  = hh * r1 + kk * r2
        call gather(self, loc, entry_bases(self, ent, 1, 1), v, dv)
        arg  = (reshape(hh, [n, 1]) * mlx_slice(rows, 1, 7, 7) + reshape(kk, [n, 1]) * &
               &mlx_slice(rows, 1, 8, 8)) * fs
        val  = cmplx(cos(arg), sin(arg)) * v
        call mlx_eval(val, status=status)
        if( status /= 0 )then
            self%msg = 'cartft_calc%predict: the prediction could not be evaluated'
            return
        endif
        allocate(values(n))
        call mlx_to(values, val, status=status)
        if( status /= 0 ) self%msg = 'cartft_calc%predict: the prediction could not be copied'
    end subroutine predict

    ! the graph's entries per tile and the partials per sum (a divisor of the pixel quantum)
    subroutine set_tile( self, tile, blocks )
        class(cartft_workspace), intent(inout) :: self
        integer,                 intent(in)    :: tile, blocks
        self%msg = ''
        if( tile < 1 )then
            self%msg = 'cartft_calc%set_eval_tile: refused: a tile holds at least one entry'
        else if( blocks < 1 .or. blocks > CARTFT_PIX_QUANTUM .or. modulo(CARTFT_PIX_QUANTUM, max(blocks, 1)) /= 0 )then
            self%msg = 'cartft_calc%set_eval_tile: refused: the partials per sum divide the pixel quantum'
        else
            self%tile   = tile
            self%blocks = blocks
        endif
    end subroutine set_tile

    ! the entries evaluated and the tiles launched
    pure function get_counts( self ) result(c)
        class(cartft_workspace), intent(in) :: self
        integer(int64) :: c(2)
        c = self%counts
    end function get_counts

    ! the seconds of the uploads, of the evaluations (graphs built and evaluated) and of the partials' copies
    pure function get_seconds( self ) result(t)
        class(cartft_workspace), intent(in) :: self
        real(real64) :: t(3)
        t = self%stage_s
    end function get_seconds

    pure function message( self ) result(msg)
        class(cartft_workspace), intent(in) :: self
        character(len=:), allocatable :: msg
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
    end function message

    ! idempotent teardown: the cubes, the bank, the batch and the settings
    subroutine kill( self )
        class(cartft_workspace), intent(inout) :: self
        integer :: i
        if( allocated(self%cubes) )then
            do i = 1, size(self%cubes)
                call self%cubes(i)%kill()
            end do
            deallocate(self%cubes)
        endif
        if( allocated(self%l_cube) ) deallocate(self%l_cube)
        if( allocated(self%bank_pos) ) deallocate(self%bank_pos)
        call self%bank%kill()
        call self%observed%kill()
        call self%transfer%kill()
        call self%table%kill()
        call self%member%kill()
        call kill_kernels(self)
        self%nbuilt  = 0
        self%kern_s  = 0._real64
        self%form    = CARTFT_FORMS%graph
        self%tg      = CARTFT_FUSED_TG
        self%quantum = CARTFT_FUSED_QUANTUM
        self%fparts  = CARTFT_PARTIALS_FUSED
        self%comp    = CARTFT_FUSED_COMPENSATED
        self%box     = 0
        self%m       = 0
        self%e       = 0
        self%npix    = 0
        self%nslots  = 0
        self%nshell  = 0
        self%tile    = CARTFT_TILE_DEFAULT
        self%blocks  = CARTFT_PARTIALS
        self%l_bank  = .false.
        self%l_ptcls = .false.
        self%counts  = 0_int64
        self%stage_s = 0._real64
        self%msg     = ''
    end subroutine kill

    real(real64) function seconds_since( t0 )
        integer(int64), intent(in) :: t0
        integer(int64) :: t1, rate
        call system_clock(t1, rate)
        seconds_since = real(t1 - t0, real64) / real(rate, real64)
    end function seconds_since

    subroutine cartft_workspace_final( self )
        type(cartft_workspace), intent(inout) :: self
        call self%kill()
    end subroutine cartft_workspace_final

end module mlxf_toy_cartft_workspace
