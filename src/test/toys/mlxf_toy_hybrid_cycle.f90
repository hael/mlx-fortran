!@descr: the toy hybrid_cycle (test only): the connected chain of an iteration on the toys' classes, reference preparation, matching, pose refinement, insertion and the PCG, the maps of one iteration the next one's references
! Host code with no device state of its own, as cartft_pose_opt: its calculators take the MLX backend where the
! setting asks for the GPU (reference preparation, matching, pose, PCG) and the host's otherwise; the insertion is
! the PCG toy's host accumulation on both routes, its packed accumulators handed to the device's PCG on the GPU's.
! The particles are a fixture's, each one image's two forms (Cartesian, polar); every stage takes what the one before
! handed over (hybrid_poses) and records its route. A refusal of a calculator stops the iteration with its message.
! Under a map path the matching runs SIMPLE's screen and refinement after the rows, its searches on a host calculator.
module mlxf_toy_hybrid_cycle
use, intrinsic :: iso_fortran_env, only: real32, real64
!$ use omp_lib,                  only: omp_get_thread_num, omp_get_max_threads
use mlxf_test_defs,              only: PCG_LAMBDA, WORKFLOW_PCG_MSKRAD_FRAC, MAXIMGBATCHSZ, OSMPL_PAD_FAC, PROJ_FORMS, &
                                       PROJ_TG_DEFAULT, POLARFT_REF_ROUTES, POLARFT_TAILS, WORKFLOW_MATCH_BT, &
                                       WORKFLOW_MATCH_RT, CARTFT_FORMS, CARTFT_TILE_DEFAULT, CARTFT_PARTIALS, &
                                       CARTFT_FUSED_TG, CARTFT_FUSED_QUANTUM, CARTFT_PARTIALS_FUSED, &
                                       CARTFT_FUSED_COMPENSATED, CARTFT_TRS, CARTFT_ROTATION_BOUND, HYBRID_SEED, &
                                       WORKFLOW_MATCH_PROJS_NS, WORKFLOW_MATCH_TRS, WORKFLOW_MATCH_SHIFT_SIGMA, &
                                       WORKFLOW_MATCH_SMPD, WORKFLOW_MATCH_SHSIG, parameters, fplane_type, ori, &
                                       cartft_pose_batch, hybrid_fixture, hybrid_cycle_spec, hybrid_poses
use mlxf_test_fftw,              only: fftw_available
use mlxf_toy_polarft_calc,       only: polarft_calc, vol_pad2ref_pfts_opt
use mlxf_toy_projector,          only: projector
use mlxf_toy_eul_prob_tab,       only: eul_prob_tab
use mlxf_toy_eul_prob_tab_utils, only: posterior_temperature
use mlxf_toy_cartft_calc,        only: cartft_calc
use mlxf_toy_cartft_pose_opt,    only: cartft_pose_opt
use mlxf_toy_reconstructor,      only: reconstructor
use mlxf_toy_pcg_solver,         only: pcg_solver_outcome
implicit none

public :: hybrid_cycle, pack_raw_accum
private

real(real64),     parameter :: PI     = acos(-1._real64)
real(real64),     parameter :: TWOPI  = 2._real64 * PI
! the stages of an iteration
integer,          parameter :: NSTAGE = 5

character(len=*), parameter :: STAGE_NAMES(NSTAGE) = [character(len=18) :: 'prepare_references', 'match', 'pose', &
    &'insert', 'pcg']

! the chain: its setting, the fixture it reads (its particles are never copied), the calculators (psrch: the map
! path's host calculator of the searches, the polar one itself on the host route), the current half maps and the
! reference generation they made, the poses handed over, and per stage the route it took
type :: hybrid_cycle
    type(hybrid_cycle_spec)           :: spec
    type(hybrid_fixture), pointer     :: fx => null()
    type(parameters)                  :: params
    type(polarft_calc),   pointer     :: pftc => null()
    type(polarft_calc),   pointer     :: psrch => null()
    type(projector)                   :: vol, vol_pad
    type(eul_prob_tab)                :: tab
    type(cartft_calc),    allocatable :: cftc
    type(cartft_pose_opt)             :: opt
    type(reconstructor),  allocatable :: racc(:), rsol(:)
    type(fplane_type),    allocatable :: planes(:)
    complex(real32),      allocatable :: obs(:,:,:)
    real(real32),         allocatable :: maps(:,:,:,:)
    type(hybrid_poses)                :: poses
    integer                           :: ref_gen  = 0
    integer                           :: map_gen  = 0
    integer                           :: niters(2) = 0
    character(len=:),     allocatable :: msg
    character(len=96)                 :: routes(NSTAGE) = ''
    logical                           :: exists = .false.

contains

    procedure :: new
    procedure :: kill
    procedure :: set_maps
    procedure :: prep_refs
    procedure :: match
    procedure :: refine
    procedure :: insert
    procedure :: reconstruct
    procedure :: iterate
    procedure :: message
    procedure :: stage_name
    procedure :: nstages
end type hybrid_cycle

contains

    ! the chain on fixture fx in setting spec: the calculators made once (the host's transforms planned here, by
    ! measurement where spec%l_measure), the references' weights and the particles' slots set; a refusal (message)
    subroutine new( self, spec, fx )
        class(hybrid_cycle),          intent(inout) :: self
        type(hybrid_cycle_spec),      intent(in)    :: spec
        type(hybrid_fixture), target, intent(in)    :: fx
        real(real64), allocatable :: wk(:,:)
        integer                   :: h, k, n, nk, i, nb
        call self%kill()
        self%msg  = ''
        self%spec = spec
        self%fx   => fx
        n  = fx%spec%box
        nk = fx%spec%kfromto(2) - fx%spec%kfromto(1) + 1
        if( spec%nthr < 1 .or. spec%batch < 1 .or. spec%pcg_iters < 1 .or. size(fx%id) < 1 )then
            self%msg = 'hybrid_cycle%new: refused: a team, a batch, PCG iterations and particles of at least one'
            return
        endif
        self%params = parameters(pftsz=fx%spec%pftsz, box=n, nthr=spec%nthr, nspace=fx%spec%nrefs, nstates=1, &
            &box_crop=n, l_mlx=spec%l_gpu, l_fft=(.not. spec%l_gpu) .or. fftw_available(), &
            &l_fftw_measure=spec%l_measure)
        if( spec%refine /= 'none' )then
            self%params%trs         = WORKFLOW_MATCH_TRS
            self%params%shift_sigma = WORKFLOW_MATCH_SHIFT_SIGMA
            self%params%smpd        = WORKFLOW_MATCH_SMPD
        endif
        ! the polar calculator: both halves' references, every particle's slot, the shells' weights k / sigma2
        allocate(self%pftc)
        call self%pftc%new(self%params, fx%spec%nrefs, [fx%id(1), fx%id(size(fx%id))], fx%spec%kfromto)
        if( note(self, 'new: polarft_calc%new', self%pftc%message()) ) return
        allocate(wk(nk, 2))
        do h = 1, 2
            do k = 1, nk
                wk(k, h) = real(fx%spec%kfromto(1) + k - 1, real64) / real(fx%psigma2(fx%spec%kfromto(1) + k - 1, h), &
                    &real64)
            end do
        end do
        call self%pftc%set_sigma2_weights(wk)
        if( note(self, 'new: set_sigma2_weights', self%pftc%message()) ) return
        if( spec%refine /= 'none' ) call new_search_calc(self, wk)
        if( len(self%msg) > 0 ) return
        if( spec%l_gpu )then
            call self%pftc%set_ref_route(POLARFT_REF_ROUTES%device)
            if( note(self, 'new: set_ref_route', self%pftc%message()) ) return
            call self%pftc%set_tail_form(POLARFT_TAILS%metal)
            if( note(self, 'new: set_tail_form', self%pftc%message()) ) return
            call self%pftc%set_tile_plan(WORKFLOW_MATCH_BT, WORKFLOW_MATCH_RT)
            if( note(self, 'new: set_tile_plan', self%pftc%message()) ) return
        endif
        ! the Cartesian calculator of a batch and its optimizer
        nb = pose_batch(self)
        allocate(self%cftc)
        call self%cftc%new(1, n, nb, params=parameters(nthr=spec%nthr, l_mlx=spec%l_gpu, &
            &l_fftw_measure=spec%l_measure))
        if( note(self, 'new: cartft_calc%new', self%cftc%message()) ) return
        if( spec%l_gpu )then
            call self%cftc%set_eval_form(spec%pose_form)
            if( note(self, 'new: set_eval_form', self%cftc%message()) ) return
            call self%cftc%set_eval_tile(CARTFT_TILE_DEFAULT, CARTFT_PARTIALS)
            if( note(self, 'new: set_eval_tile', self%cftc%message()) ) return
            call self%cftc%set_eval_kernel(CARTFT_FUSED_TG, CARTFT_FUSED_QUANTUM, CARTFT_PARTIALS_FUSED, &
                &CARTFT_FUSED_COMPENSATED)
            if( note(self, 'new: set_eval_kernel', self%cftc%message()) ) return
        endif
        call self%cftc%set_sigma2(fx%spec%kfromto(1), fx%sigma2)
        if( note(self, 'new: set_sigma2', self%cftc%message()) ) return
        call self%opt%new(n, n, CARTFT_TRS, CARTFT_ROTATION_BOUND)
        if( note(self, 'new: cartft_pose_opt%new', self%opt%message()) ) return
        ! the PCG: the host's accumulation per half, and its solve on the route's backend (the same objects on the host)
        allocate(self%racc(2))
        do h = 1, 2
            call self%racc(h)%new(n, lambda=PCG_LAMBDA, params=parameters(nthr=spec%nthr, l_mlx=.false., &
                &l_fftw_measure=spec%l_measure .and. .not. spec%l_gpu))
            if( note(self, 'new: reconstructor%new', self%racc(h)%message()) ) return
            call self%racc(h)%set_window_sphere(WORKFLOW_PCG_MSKRAD_FRAC * real(n, real32))
        end do
        if( spec%l_gpu )then
            allocate(self%rsol(2))
            do h = 1, 2
                call self%rsol(h)%new(n, lambda=PCG_LAMBDA, params=parameters(l_mlx=.true.))
                if( note(self, 'new: reconstructor%new', self%rsol(h)%message()) ) return
                call self%rsol(h)%set_window_sphere(WORKFLOW_PCG_MSKRAD_FRAC * real(n, real32))
            end do
        endif
        ! the insertion's batch of planes, made once
        allocate(self%planes(MAXIMGBATCHSZ))
        do i = 1, MAXIMGBATCHSZ
            allocate(self%planes(i)%cmplx_plane(-n / 2:n / 2, -n / 2:0), self%planes(i)%ctfsq_plane(-n / 2:n / 2, -n / 2:0))
            self%planes(i)%nyq    = n / 2
            self%planes(i)%frlims = reshape([-n, -n, -n, n, n, n], [3, 2])
        end do
        allocate(self%maps(n, n, n, 2), self%obs(-n / 2:n / 2, -n / 2:n / 2, spec%nthr))
        self%maps    = fx%maps
        ! no references yet: matching before prep_refs is refused
        self%ref_gen = -1
        call alloc_poses(self%poses, size(fx%id))
        self%exists = .true.
    end subroutine new

    ! the map path's host calculator of the searches, its continuous evaluators made before any reference: on the
    ! host route the polar calculator itself, on the GPU's a host calculator of the same weights
    subroutine new_search_calc( self, wk )
        class(hybrid_cycle), intent(inout) :: self
        real(real64),        intent(in)    :: wk(:,:)
        type(parameters) :: ph
        if( .not. self%spec%l_gpu )then
            self%psrch => self%pftc
        else
            ph       = self%params
            ph%l_mlx = .false.
            ph%l_fft = .true.
            allocate(self%psrch)
            call self%psrch%new(ph, self%fx%spec%nrefs, [self%fx%id(1), self%fx%id(size(self%fx%id))], &
                &self%fx%spec%kfromto)
            if( note(self, 'new: polarft_calc%new (searches)', self%psrch%message()) ) return
            call self%psrch%set_sigma2_weights(wk)
            if( note(self, 'new: set_sigma2_weights (searches)', self%psrch%message()) ) return
        endif
        call self%psrch%new_grad_work()
        if( note(self, 'new: new_grad_work', self%psrch%message()) ) return
    end subroutine new_search_calc

    ! the calculators released, the fixture let go; idempotent
    subroutine kill( self )
        class(hybrid_cycle), intent(inout) :: self
        integer :: h
        if( associated(self%psrch) )then
            call self%tab%kill()
            if( .not. associated(self%psrch, self%pftc) )then
                call self%psrch%kill()
                deallocate(self%psrch)
            endif
            nullify(self%psrch)
        endif
        if( associated(self%pftc) )then
            call self%tab%kill()
            call self%pftc%kill()
            deallocate(self%pftc)
        endif
        call self%vol%kill()
        call self%vol_pad%kill()
        if( allocated(self%cftc) )then
            call self%cftc%kill()
            deallocate(self%cftc)
        endif
        call self%opt%kill()
        if( allocated(self%racc) )then
            do h = 1, size(self%racc)
                call self%racc(h)%kill()
            end do
            deallocate(self%racc)
        endif
        if( allocated(self%rsol) )then
            do h = 1, size(self%rsol)
                call self%rsol(h)%kill()
            end do
            deallocate(self%rsol)
        endif
        if( allocated(self%planes) ) deallocate(self%planes)
        if( allocated(self%obs) ) deallocate(self%obs)
        if( allocated(self%maps) ) deallocate(self%maps)
        self%poses   = hybrid_poses()
        self%fx      => null()
        self%ref_gen = 0
        self%map_gen = 0
        self%niters  = 0
        self%routes  = ''
        self%exists  = .false.
    end subroutine kill

    ! the half maps the next iteration prepares its references from (box**3, 2), and the shifts its pose starts from
    ! zero: a pass's start
    subroutine set_maps( self, maps )
        class(hybrid_cycle), intent(inout) :: self
        real(real32),        intent(in)    :: maps(:,:,:,:)
        if( .not. self%exists ) return
        self%maps         = maps
        self%map_gen      = self%map_gen + 1
        self%poses%sstart = 0._real64
    end subroutine set_maps

    ! one connected iteration: its five stages in order
    subroutine iterate( self )
        class(hybrid_cycle), intent(inout) :: self
        call self%prep_refs()
        call self%match()
        call self%refine()
        call self%insert()
        call self%reconstruct()
    end subroutine iterate

    ! the references of both halves from the current maps, as SIMPLE's reprojection: per half the map padded and
    ! transformed, the cube expanded, the bank projected into the polar calculator; then the memos
    subroutine prep_refs( self )
        class(hybrid_cycle), intent(inout) :: self
        type(parameters) :: pp
        integer          :: h, n
        if( stopped(self) ) return
        n = self%fx%spec%box
        do h = 1, 2
            call self%vol%new([n, n, n], 1._real32, params=parameters(nthr=self%spec%nthr, l_mlx=self%spec%l_gpu))
            if( note(self, 'prepare_references: new', self%vol%message()) ) return
            call self%vol%set_rmat(self%maps(:, :, :, h), .false.)
            pp = self%params
            call self%vol_pad%new(OSMPL_PAD_FAC * [n, n, n], 1._real32, params=pp)
            if( note(self, 'prepare_references: new', self%vol_pad%message()) ) return
            if( self%spec%l_gpu )then
                call self%vol_pad%set_fproject_form(self%spec%proj_form)
                call self%vol_pad%set_fproject_tile(self%spec%proj_tile, PROJ_TG_DEFAULT)
                if( note(self, 'prepare_references: set_fproject_tile', self%vol_pad%message()) ) return
            endif
            call self%vol%pad_fft(self%vol_pad)
            if( note(self, 'prepare_references: pad_fft', self%vol%message()) ) return
            call self%vol_pad%expand_cmat()
            if( note(self, 'prepare_references: expand_cmat', self%vol_pad%message()) ) return
            call vol_pad2ref_pfts_opt(self%pftc, self%vol_pad, self%fx%rref, 1, h == 1)
            if( note(self, 'prepare_references: vol_pad2ref_pfts_opt', self%pftc%message()) ) return
            call self%vol%kill()
            call self%vol_pad%kill()
        end do
        ! the map path's host calculator takes the projected sections before the memos replace them
        if( associated(self%psrch) .and. self%spec%l_gpu ) call copy_refs(self)
        if( stopped(self) ) return
        call self%pftc%memoize_refs()
        if( note(self, 'prepare_references: memoize_refs', self%pftc%message()) ) return
        self%ref_gen = self%map_gen
        if( self%spec%l_gpu )then
            self%routes(1) = 'gpu: device reference route, '//trim(merge('fused gather', 'graph gather', &
                &self%spec%proj_form == PROJ_FORMS%fused))
        else
            self%routes(1) = 'host: FFTW''s padded transform, the host gather and memos'
        endif
    end subroutine prep_refs

    ! the device's projected sections of both halves set on the map path's host calculator, then its memos
    subroutine copy_refs( self )
        class(hybrid_cycle), intent(inout) :: self
        complex(real32), allocatable :: pft(:,:)
        integer                      :: h, r
        allocate(pft(self%fx%spec%pftsz, self%fx%spec%kfromto(1):self%fx%spec%kfromto(2)))
        do h = 1, 2
            do r = 1, self%fx%spec%nrefs
                call self%pftc%get_ref_pft(r, h == 1, pft)
                if( note(self, 'prepare_references: get_ref_pft', self%pftc%message()) ) return
                call self%psrch%set_ref_pft(r, cmplx(pft, kind=real64), h == 1)
                if( note(self, 'prepare_references: set_ref_pft (searches)', self%psrch%message()) ) return
            end do
        end do
        call self%psrch%memoize_refs()
        if( note(self, 'prepare_references: memoize_refs (searches)', self%psrch%message()) ) return
    end subroutine copy_refs

    ! the particles set and memoized (their polar sections unshifted: matching searches no shift), the dense table
    ! filled with its draws, and each particle's best pair taken (its smallest drawn distance, the first reference
    ! on a tie) with that pair's in-plane rotation; the pose's start from it
    subroutine match( self )
        class(hybrid_cycle), intent(inout) :: self
        real(real32), allocatable :: dists(:,:), temps(:)
        integer,      allocatable :: irots(:,:), order(:)
        real(real64)              :: m(2, 2), ang
        integer                   :: i, j, r, nrots
        if( stopped(self) ) return
        if( self%ref_gen /= self%map_gen )then
            self%msg = 'hybrid_cycle%match: refused: the references are not those of the current maps (generation '// &
                &itoa(self%ref_gen)//', maps '//itoa(self%map_gen)//')'
            return
        endif
        call set_particles(self, self%pftc)
        if( stopped(self) ) return
        if( associated(self%psrch) .and. self%spec%l_gpu ) call set_particles(self, self%psrch)
        if( stopped(self) ) return
        ! the table of these references: every particle, its draws keyed by the fixture's seed and the references'
        ! indices
        call self%tab%new_pipeline(self%params, self%pftc, self%fx%id)
        if( note(self, 'match: eul_prob_tab%new_pipeline', self%tab%message()) ) return
        call self%tab%set_draw_keys(HYBRID_SEED, [(r, r = 1, self%fx%spec%nrefs)])
        if( note(self, 'match: set_draw_keys', self%tab%message()) ) return
        allocate(temps(size(self%fx%id)), source=1._real32)
        ! under the map path SIMPLE's posterior temperatures of the particles' weighted power, and its model
        if( associated(self%psrch) )then
            do i = 1, size(self%fx%id)
                temps(i) = real(self%params%prob_beta * real(posterior_temperature(self%psrch%wsqsum_ptcl_band( &
                    &self%fx%id(i), self%fx%spec%kfromto(2)), self%fx%spec%pftsz), real64), real32)
            end do
        endif
        call self%tab%set_temps(temps)
        if( note(self, 'match: set_temps', self%tab%message()) ) return
        call self%tab%set_fill_options(self%spec%match_nb, 1, .false., .false.)
        if( note(self, 'match: set_fill_options', self%tab%message()) ) return
        if( associated(self%psrch) )then
            call self%tab%set_iteration_model(WORKFLOW_MATCH_PROJS_NS, 0._real32)
            if( note(self, 'match: set_iteration_model', self%tab%message()) ) return
            call self%tab%set_map_path(spread(WORKFLOW_MATCH_SHSIG, 1, size(self%fx%id)), self%psrch, &
                &host_maps=self%spec%refine == 'map')
            if( note(self, 'match: set_map_path', self%tab%message()) ) return
        endif
        call self%tab%fill_tab_range(1, size(self%fx%id))
        if( note(self, 'match: fill_tab_range', self%tab%message()) ) return
        call self%tab%batch_entries(dists, irots, order)
        if( note(self, 'match: batch_entries', self%tab%message()) ) return
        nrots = 2 * self%fx%spec%pftsz
        do j = 1, size(order)
            i = order(j)
            self%poses%iref(i) = minloc(dists(:, j), dim=1)
            self%poses%irot(i) = irots(self%poses%iref(i), j)
            ! the start: blockdiag(M^T, 1) R_ref, M the in-plane frame of irot (rows [c, s], [-s, c])
            ang    = TWOPI * real(self%poses%irot(i) - 1, real64) / real(nrots, real64)
            m(1, :) = [cos(ang), sin(ang)]
            m(2, :) = [-sin(ang), cos(ang)]
            self%poses%rstart(:, :, i)   = real(self%fx%rref(:, :, self%poses%iref(i)), real64)
            self%poses%rstart(1:2, :, i) = matmul(transpose(m), real(self%fx%rref(1:2, :, self%poses%iref(i)), real64))
        end do
        if( self%spec%l_gpu )then
            self%routes(2) = 'gpu: the dense table with the metal tail'
        else
            self%routes(2) = 'host: the block kernel and FFTW''s inverse transform'
        endif
        if( associated(self%psrch) ) self%routes(2) = trim(self%routes(2))//'; map path '// &
            &trim(self%spec%refine)

    end subroutine match

    ! the poses refined from the starts, in batches of the team's slots: the references of both halves set from the
    ! current maps, each batch's particles staged (the Cartesian form phase-flipped by the sign of its CTF, the
    ! modulus the calculator's transfer) and refined to every status; the starts' shifts are the last iteration's
    subroutine refine( self )
        class(hybrid_cycle), intent(inout) :: self
        type(cartft_pose_batch) :: batch
        integer                 :: nb, i0, i1, i, s, np, ith, nt
        if( stopped(self) ) return
        np = size(self%fx%id)
        call self%cftc%set_ref(1, .true., self%maps(:, :, :, 1))
        if( note(self, 'pose: set_ref', self%cftc%message()) ) return
        call self%cftc%set_ref(1, .false., self%maps(:, :, :, 2))
        if( note(self, 'pose: set_ref', self%cftc%message()) ) return
        nb = pose_batch(self)
        ! a slot's staging buffer per thread of the team at hand
        nt = 1
        !$ nt = omp_get_max_threads()
        if( size(self%obs, 3) < nt )then
            deallocate(self%obs)
            allocate(self%obs(lbound(self%fx%cart, 1):ubound(self%fx%cart, 1), lbound(self%fx%cart, 2):ubound(self%fx%cart, &
                &2), nt))
        endif
        do i0 = 1, np, nb
            i1 = min(np, i0 + nb - 1)
            !$omp parallel do default(shared) private(i, s, ith) schedule(static) proc_bind(close)
            do i = i0, i1
                s   = i - i0 + 1
                ith = 1
                !$ ith = omp_get_thread_num() + 1
                self%obs(:, :, ith) = self%fx%cart(:, :, i) * sign(1._real32, self%fx%ctf(:, :, i))
                call self%cftc%set_ptcl(s, self%obs(:, :, ith), self%fx%ctf(:, :, i), self%fx%half(i), &
                    &self%fx%spec%kfromto)
            end do
            !$omp end parallel do
            if( note(self, 'pose: set_ptcl', self%cftc%message()) ) return
            allocate(batch%iptcl(i1 - i0 + 1), batch%state(i1 - i0 + 1), batch%iseven(i1 - i0 + 1), &
                &batch%rotmat(3, 3, i1 - i0 + 1), batch%shift(2, i1 - i0 + 1))
            do i = i0, i1
                s = i - i0 + 1
                batch%iptcl(s)        = s
                batch%state(s)        = 1
                batch%iseven(s)       = self%fx%half(i) == 1
                batch%rotmat(:, :, s) = self%poses%rstart(:, :, i)
                batch%shift(:, s)     = self%poses%sstart(:, i)
            end do
            call self%opt%refine_pose_batch(self%cftc, batch)
            if( note(self, 'pose: refine_pose_batch', self%opt%message()) ) return
            do i = i0, i1
                s = i - i0 + 1
                self%poses%rot(:, :, i) = batch%rotmat(:, :, s)
                self%poses%shift(:, i)  = batch%shift(:, s)
                self%poses%status(i)    = batch%status(s)
            end do
            batch = cartft_pose_batch()
        end do
        if( self%spec%l_gpu )then
            if( self%cftc%eval_form() /= self%spec%pose_form )then
                self%msg = 'hybrid_cycle%refine: refused: the pose evaluation ran in another form than the one '// &
                    &'asked (a fallback is not the asked route)'
                return
            endif
            self%routes(3) = 'gpu: the '//trim(merge('fused', 'graph', self%spec%pose_form == CARTFT_FORMS%fused))// &
                &' pose evaluation, the batch in lockstep'
        else
            self%routes(3) = 'host: FFTW''s 3D transform per reference, one particle per thread to its end'
        endif
    end subroutine refine

    ! the refined poses' planes accumulated per half on the host (the PCG toy's entry): per particle CTF X with the
    ! refined shift removed and CTF**2, on the plane's disc, at the refined rotation; the next iteration starts from
    ! the refined shifts
    subroutine insert( self )
        class(hybrid_cycle), intent(inout) :: self
        type(ori), allocatable :: os(:)
        integer,   allocatable :: idx(:)
        integer                :: h, nh, j0, j1, j, i, nbp
        if( stopped(self) ) return
        do h = 1, 2
            idx = pack([(i, i = 1, size(self%fx%id))], self%fx%half == h)
            nh  = size(idx)
            if( allocated(os) ) deallocate(os)
            allocate(os(nh))
            do j = 1, nh
                os(j)%rmat  = real(self%poses%rot(:, :, idx(j)), real32)
                os(j)%eo    = h - 1
                os(j)%w     = 1._real32
                self%poses%rins(:, :, idx(j)) = os(j)%rmat
                self%poses%sins(:, idx(j))    = self%poses%shift(:, idx(j))
                self%poses%ihalf(idx(j))      = h
            end do
            call self%racc(h)%prep_particles(os)
            call self%racc(h)%begin_accum()
            if( note(self, 'insert: begin_accum', self%racc(h)%message()) ) return
            nbp = MAXIMGBATCHSZ
            if( self%spec%l_plain ) nbp = 1
            do j0 = 1, nh, nbp
                j1 = min(nh, j0 + nbp - 1)
                !$omp parallel do default(shared) private(j) schedule(static) proc_bind(close)
                do j = j0, j1
                    call make_plane(self, idx(j), self%planes(j - j0 + 1))
                end do
                !$omp end parallel do
                call self%racc(h)%accumulate_batch(self%planes, j1 - j0 + 1, j0)
                if( note(self, 'insert: accumulate_batch', self%racc(h)%message()) ) return
            end do
        end do
        self%poses%sstart = self%poses%shift
        self%routes(4)    = 'host: the PCG toy''s accumulation of the planes (the batch walk, '// &
            &trim(merge('a particle at a time', 'by batches          ', self%spec%l_plain))//')'
    end subroutine insert

    ! plane of particle i in p: CTF X exp(-2 pi i (h s1 + k s2) / box) and CTF**2 on h**2 + k**2 <= (box/2)**2, k <= 0
    subroutine make_plane( self, i, p )
        class(hybrid_cycle), intent(in)    :: self
        integer,             intent(in)    :: i
        type(fplane_type),   intent(inout) :: p
        real(real64) :: arg, s(2)
        integer      :: h, k, r, n
        n = self%fx%spec%box
        r = n / 2
        s = self%poses%shift(:, i)
        p%cmplx_plane = (0._real32, 0._real32)
        p%ctfsq_plane = 0._real32
        do k = -r, 0
            do h = -r, r
                if( h * h + k * k > r * r ) cycle
                arg = -TWOPI * (real(h, real64) * s(1) + real(k, real64) * s(2)) / real(n, real64)
                p%cmplx_plane(h, k) = cmplx(real(self%fx%ctf(h, k, i), real64) * cmplx(self%fx%cart(h, k, i), &
                    &kind=real64) * cmplx(cos(arg), sin(arg), real64), kind=real32)
                p%ctfsq_plane(h, k) = self%fx%ctf(h, k, i)**2
            end do
        end do
    end subroutine make_plane

    ! per half the accumulation closed and the PCG solved from zero at the setting's iterations, the map the next
    ! iteration's: on the GPU's route the packed accumulators handed to the device's reconstructor first
    subroutine reconstruct( self )
        class(hybrid_cycle), intent(inout) :: self
        type(pcg_solver_outcome)     :: oc
        complex(real32), allocatable :: b(:,:,:), bp(:,:,:)
        real(real32),    allocatable :: d(:,:,:), dp(:,:,:), x(:,:,:)
        integer                      :: h, n
        if( stopped(self) ) return
        n = self%fx%spec%box
        allocate(x(n, n, n))
        do h = 1, 2
            if( self%spec%l_gpu )then
                call self%racc(h)%get_raw_accum(b, d)
                if( note(self, 'pcg: get_raw_accum', self%racc(h)%message()) ) return
                call pack_raw_accum(n, b, d, bp, dp)
                deallocate(b, d)
                call self%rsol(h)%set_raw_accum(bp, dp)
                if( note(self, 'pcg: set_raw_accum', self%rsol(h)%message()) ) return
                call solve_half(self%rsol(h))
            else
                call solve_half(self%racc(h))
            endif
            if( len(self%msg) > 0 ) return
            self%maps(:, :, :, h) = x
            self%niters(h)        = oc%iteration_count
        end do
        self%map_gen = self%map_gen + 1
        if( self%spec%l_gpu )then
            self%routes(5) = 'gpu: the PCG on the MLX backend from the host''s packed accumulators'
        else
            self%routes(5) = 'host: the PCG on FFTW''s transforms of the padded lattice'
        endif

      contains

        subroutine solve_half( rec )
            type(reconstructor), intent(inout) :: rec
            call rec%end_accum(.true.)
            if( note(self, 'pcg: end_accum', rec%message()) ) return
            x = 0._real32
            call rec%solve_accum(x, maxits=self%spec%pcg_iters, rtol=0._real32, outcome=oc)
            if( note(self, 'pcg: solve_accum', rec%message()) ) return
            if( oc%iteration_count /= self%spec%pcg_iters )then
                self%msg = 'hybrid_cycle%reconstruct: the solve ended as '//trim(oc%stop_reason)//' after '// &
                    &itoa(oc%iteration_count)//' iterations'
                return
            endif
            if( .not. all(abs(x) <= huge(1._real32)) ) self%msg = 'hybrid_cycle%reconstruct: the map is not finite'
        end subroutine solve_half

    end subroutine reconstruct

    ! the open accumulators b, d (h -n..n, k and m -n..n-1 of the padded lattice of 2 n) packed as the PCG takes
    ! summed ones: (n + 1, 2 n, 2 n), h = 0 .. n first (the Nyquist mate h = n read at -n), k and m at 1 + modulo
    subroutine pack_raw_accum( n, b, d, bp, dp )
        integer,                      intent(in)  :: n
        complex(real32),              intent(in)  :: b(-n:, -n:, -n:)
        real(real32),                 intent(in)  :: d(-n:, -n:, -n:)
        complex(real32), allocatable, intent(out) :: bp(:,:,:)
        real(real32),    allocatable, intent(out) :: dp(:,:,:)
        integer :: h, k, m, hh
        allocate(bp(n + 1, 2 * n, 2 * n), dp(n + 1, 2 * n, 2 * n))
        !$omp parallel do default(shared) private(h, k, m, hh) schedule(static) proc_bind(close)
        do m = -n, n - 1
            do k = -n, n - 1
                do h = 0, n
                    hh = h
                    if( h == n ) hh = -n
                    bp(h + 1, 1 + modulo(k, 2 * n), 1 + modulo(m, 2 * n)) = b(hh, k, m)
                    dp(h + 1, 1 + modulo(k, 2 * n), 1 + modulo(m, 2 * n)) = d(hh, k, m)
                end do
            end do
        end do
        !$omp end parallel do
    end subroutine pack_raw_accum

    ! the first refusal, '' when none
    function message( self ) result(m)
        class(hybrid_cycle), intent(in) :: self
        character(len=:), allocatable :: m
        m = ''
        if( allocated(self%msg) ) m = self%msg
    end function message

    pure integer function nstages( self )
        class(hybrid_cycle), intent(in) :: self
        nstages = NSTAGE
    end function nstages

    ! the name of stage k of an iteration
    function stage_name( self, k ) result(s)
        class(hybrid_cycle), intent(in) :: self
        integer,             intent(in) :: k
        character(len=:), allocatable :: s
        s = trim(STAGE_NAMES(k))
    end function stage_name

    ! ---- private ---------------------------------------------------------------------------------------------

    ! the pose's batch: the setting's particles per thread over the team, one per thread in the plain composition
    pure integer function pose_batch( self )
        class(hybrid_cycle), intent(in) :: self
        pose_batch = self%spec%batch * self%spec%nthr
        if( self%spec%l_plain ) pose_batch = self%spec%nthr
        pose_batch = min(pose_batch, size(self%fx%id))
    end function pose_batch

    subroutine alloc_poses( p, np )
        type(hybrid_poses), intent(inout) :: p
        integer,            intent(in)    :: np
        allocate(p%iref(np), p%irot(np), p%rstart(3, 3, np), p%sstart(2, np), p%rot(3, 3, np), p%shift(2, np), &
            &p%status(np), p%rins(3, 3, np), p%sins(2, np), p%ihalf(np))
        p%iref   = 0
        p%irot   = 0
        p%rstart = 0._real64
        p%sstart = 0._real64
        p%rot    = 0._real64
        p%shift  = 0._real64
        p%status = 0
        p%rins   = 0._real32
        p%sins   = 0._real64
        p%ihalf  = 0
    end subroutine alloc_poses

    ! no chain, or an earlier refusal: the stage does nothing
    logical function stopped( self )
        class(hybrid_cycle), intent(inout) :: self
        stopped = .true.
        if( .not. self%exists )then
            self%msg = 'hybrid_cycle: refused: no chain (new)'
            return
        endif
        stopped = len(self%msg) > 0
    end function stopped

    ! the fixture's particles set on a polar calculator (each CTF before its section), then memoized
    subroutine set_particles( self, calc )
        class(hybrid_cycle), intent(inout) :: self
        type(polarft_calc),  intent(inout) :: calc
        integer :: i
        do i = 1, size(self%fx%id)
            call calc%set_eo(self%fx%id(i), self%fx%half(i) == 1)
            call calc%set_ptcl_ctfmat(self%fx%id(i), self%fx%pctf(:, :, i))
            call calc%set_ptcl_pft(self%fx%id(i), self%fx%pft(:, :, i))
            if( note(self, 'match: set_ptcl_pft', calc%message()) ) return
        end do
        call calc%memoize_ptcls()
        if( note(self, 'match: memoize_ptcls', calc%message()) ) return
    end subroutine set_particles

    ! keeps the first refusal of a stage; true when there is one
    logical function note( self, what, m )
        class(hybrid_cycle), intent(inout) :: self
        character(len=*),    intent(in)    :: what, m
        if( len(self%msg) == 0 .and. len(m) > 0 ) self%msg = 'hybrid_cycle: '//what//': '//m
        note = len(self%msg) > 0
    end function note

    pure function itoa( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa

end module mlxf_toy_hybrid_cycle
