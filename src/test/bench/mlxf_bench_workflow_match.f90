!@descr: the workflow benchmark's match workflow: a part's particles scored against both halves' references in the dense table, as SIMPLE's strategy fills it, on the host route with FFTW's transform or on the device's fused tail
! The data are synthetic, as the polar table benchmark's: per half WORKFLOW_MATCH_POOL reference rings with
! amplitudes decaying over the shells (references reuse them in turn), particle g in the even half when g is odd,
! its ring the CTF times a rotated reference ring plus noise (seeded by WORKFLOW_MATCH_SEED + g, so a particle is
! the same in every split), shell weights k / sigma2. The references are set and memoized once; a pass sets the
! part's particles and memoizes them, fills the table (the posterior draw of every pair), then reads the entries
! and takes each particle's best pair, which stands for SIMPLE's assignment (the toy has none). At a 2D size form=
! changes the row: a keyed prefix masked on the dense table, the prefix's pairs alone, or a classic reduction.
! Under a map path (refine=) each particle also carries a shift planted in the window search's limits and SIMPLE's
! temperature, and the pass screens and refines between the fill and the assignment, as SIMPLE's map path does.
submodule (mlxf_bench_workflow) mlxf_bench_workflow_match
!$ use omp_lib,                  only: omp_get_max_threads, omp_get_thread_num
use mlxf,                        only: mlx_synchronize
use mlxf_test_defs,              only: PFTC_BLOCK_NB, POLARFT_TAILS, POLAR_ROW_FACTOR, POLAR_FIXTURE_ERR_CPU, &
                                       POLAR_DIST_VALID, POLAR_DIST_INVALID, POLAR_SCORE_TOL_DEV, STRATEGY3D_REDUCE, &
                                       WORKFLOW_MATCH_SEED, WORKFLOW_MATCH_POOL, WORKFLOW_MATCH_BT, WORKFLOW_MATCH_RT, &
                                       WORKFLOW_MATCH2D_BT, WORKFLOW_REF_MATCH, WORKFLOW_MATCH_PROJS_NS, &
                                       WORKFLOW_MATCH_TRS, WORKFLOW_MATCH_SHIFT_SIGMA, WORKFLOW_MATCH_SMPD, &
                                       WORKFLOW_MATCH_SHSIG, WORKFLOW_MATCH_MAP_TILE, WORKFLOW_MATCH_ROWS_WINDOW, &
                                       WORKFLOW_MATCH_ROWS_DISK, WORKFLOW_MATCH_CELLS_WINDOW, &
                                       WORKFLOW_MATCH_CELLS_DISK, polar_table_entries, polar_row_check
use mlxf_toy_polarft_calc,       only: keyed_variate
use mlxf_toy_polarft_workspace,  only: pair_kernel_builds
use mlxf_toy_eul_prob_tab_utils, only: posterior_temperature, disk_radius_px
use mlxf_oracle_polar,           only: polar_compare_rows, polar_draws_off, polar_keyed_u
use mlxf_test_utils,             only: bits_equal
use mlxf_test_random,            only: set_fixed_seed, seeded_random
use mlxf_test_reduce,            only: nan_max
use mlxf_test_fftw,              only: fftw_available
implicit none

character(len=*), parameter :: STAGES(3) = [character(len=16) :: 'memoize_ptcls', 'fill_tab', 'assign']

! the stages under a map path: the dense fill's rows, SIMPLE's screen of each particle's pool, the refinement of
! its best in their cells, then the assignment
character(len=*), parameter :: STAGES_MAP(5) = [character(len=16) :: 'memoize_ptcls', 'fill_tab', 'screen', 'refine', &
                                                'assign']

! the share of the decisions the two routes of a classic reduction may differ in by a near-tie
real(real64), parameter :: NEAR_SHARE = 0.01_real64

contains

    module subroutine match_prepare( self, cfg, msg )
        class(wf_match),               intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
        complex(real64), allocatable :: pool(:,:,:,:)
        real(real32),    allocatable :: re(:,:), im(:,:), s2(:,:)
        real(real64)                 :: amp
        integer                      :: nk, npool, npart, h, r, k, g
        msg         = ''
        self%form   = cfg%form
        self%refine = cfg%refine
        self%screen = cfg%screen
        npart     = cfg%hi - cfg%lo + 1
        nk        = cfg%ws%kto - cfg%ws%kfrom + 1
        npool = min(WORKFLOW_MATCH_POOL, cfg%ws%nrefs)
        if( npart < 1 )then
            msg = 'the match workflow: a part without particles'
            return
        endif
        ! the references' rings and the shell weights, the same in every part
        call set_fixed_seed(WORKFLOW_MATCH_SEED)
        allocate(s2(nk, 2), re(cfg%ws%pftsz, nk), im(cfg%ws%pftsz, nk), pool(cfg%ws%pftsz, nk, npool, 2), &
            &self%w(nk, 2))
        call seeded_random(s2)
        do h = 1, 2
            do k = 1, nk
                self%w(k, h) = real(real(real(cfg%ws%kfrom + k - 1, real64) / (0.5_real64 + real(s2(k, h), real64)), &
                    &real32), real64)
            end do
            do r = 1, npool
                call seeded_random(re)
                call seeded_random(im)
                do k = 1, nk
                    amp = exp(-real(k - 1, real64) / real(max(1, nk / 2), real64))
                    pool(:, k, r, h) = cmplx(real(2 * re(:, k) - 1, real64) * amp, real(2 * im(:, k) - 1, real64) * &
                        &amp, real64)
                end do
            end do
        end do
        call make_particles(self, cfg, pool)
        self%pids = [(g, g = cfg%lo, cfg%hi)]
        ! the calculator of the part's particles, its references memoized once (both halves); the GPU's forms
        ! explicitly: the fused tail on the canonical tile plan. The memoization is host code in both modes: its
        ! transforms are FFTW's wherever the build has it
        self%params = parameters(pftsz=cfg%ws%pftsz, box=cfg%ws%box, nthr=cfg%nthr, l_mlx=cfg%l_gpu, &
            &l_fft=(.not. cfg%l_gpu) .or. fftw_available())
        if( self%refine /= 'none' )then
            self%params%trs         = WORKFLOW_MATCH_TRS
            self%params%shift_sigma = WORKFLOW_MATCH_SHIFT_SIGMA
            self%params%smpd        = WORKFLOW_MATCH_SMPD
        endif
        allocate(self%pftc)
        call self%pftc%new(self%params, cfg%ws%nrefs, [cfg%lo, cfg%hi], [cfg%ws%kfrom, cfg%ws%kto])
        if( note(self%pftc%message()) ) return
        ! on the host route the searches run on the fill's calculator, whose continuous evaluators come first
        if( self%refine /= 'none' .and. (.not. cfg%l_gpu .or. self%refine == 'joint_rows') )then
            call self%pftc%new_grad_work()
            if( note(self%pftc%message()) ) return
        endif
        call self%pftc%set_sigma2_weights(self%w)
        if( note(self%pftc%message()) ) return
        if( cfg%l_gpu )then
            call self%pftc%set_tail_form(POLARFT_TAILS%metal)
            if( note(self%pftc%message()) ) return
            call self%pftc%set_tile_plan(gpu_tile(cfg, 1), gpu_tile(cfg, 2))
            if( note(self%pftc%message()) ) return
        endif
        do h = 1, 2
            do r = 1, cfg%ws%nrefs
                call self%pftc%set_ref_pft(r, pool(:, :, mod(r - 1, npool) + 1, h), h == 1)
                if( note(self%pftc%message()) ) return
            end do
        end do
        call self%pftc%memoize_refs()
        if( note(self%pftc%message()) ) return
        if( self%refine /= 'none' )then
            call prepare_map_path(self, cfg, pool, msg)
            if( len(msg) > 0 ) return
        endif
        ! the driver of the part's particles: its draws keyed by the data's seed and the references' indices
        call self%tab%new_pipeline(self%params, self%pftc, self%pids)
        if( note(self%tab%message()) ) return
        call self%tab%set_draw_keys(WORKFLOW_MATCH_SEED, [(r, r = 1, cfg%ws%nrefs)])
        if( note(self%tab%message()) ) return
        call self%tab%set_temps(self%temps)
        if( note(self%tab%message()) ) return
        if( cfg%l_gpu )then
            call self%tab%set_fill_options(gpu_block(self, cfg), 1, cfg%l_agree, .false.)
        else
            call self%tab%set_fill_options(PFTC_BLOCK_NB, 1, cfg%l_agree, .false.)
        endif
        if( note(self%tab%message()) ) return
        if( self%refine /= 'none' )then
            call self%tab%set_iteration_model(WORKFLOW_MATCH_PROJS_NS, 0._real32)
            if( note(self%tab%message()) ) return
            call self%tab%set_map_path(self%shsig, self%psrch, host_maps=self%refine /= 'map_device', deferred=.true.)
            if( note(self%tab%message()) ) return
            if( self%refine == 'map_rows' .or. self%refine == 'joint_rows' )then
                call self%tab%set_screen_rows(WORKFLOW_MATCH_ROWS_WINDOW, WORKFLOW_MATCH_ROWS_DISK)
                if( note(self%tab%message()) ) return
            endif
            if( self%refine == 'joint_rows' )then
                call self%tab%set_search_rows(WORKFLOW_MATCH_CELLS_WINDOW, WORKFLOW_MATCH_CELLS_DISK)
                if( note(self%tab%message()) ) return
            endif
        endif
        allocate(self%best(npart))
        self%best = 0
        call prepare_form(self, cfg, msg)

      contains

        ! keeps the first refusal in msg; true when there is one
        logical function note( m )
            character(len=*), intent(in) :: m
            if( len(msg) == 0 .and. len(m) > 0 ) msg = m
            note = len(msg) > 0
        end function note

    end subroutine match_prepare

    ! the map path's calculators and particles: the searches on the fill's calculator in mode=cpu, else on a host
    ! calculator of the same references (its continuous evaluators first); the maps on the host's (refine=map) or the
    ! device's; every particle's prior width, and SIMPLE's posterior temperature of its weighted power on the host
    subroutine prepare_map_path( self, cfg, pool, msg )
        class(wf_match),               intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        complex(real64),               intent(in)    :: pool(:,:,:,:)
        character(len=:), allocatable, intent(inout) :: msg
        type(parameters) :: ph
        integer          :: h, r, i
        if( cfg%l_gpu )then
            ph       = self%params
            ph%l_mlx = .false.
            ph%l_fft = .true.
            allocate(self%psrch)
            call self%psrch%new(ph, cfg%ws%nrefs, [cfg%lo, cfg%hi], [cfg%ws%kfrom, cfg%ws%kto])
            if( len(self%psrch%message()) == 0 ) call self%psrch%set_sigma2_weights(self%w)
            if( len(self%psrch%message()) == 0 ) call self%psrch%new_grad_work()
            do h = 1, 2
                do r = 1, cfg%ws%nrefs
                    if( len(self%psrch%message()) == 0 ) call self%psrch%set_ref_pft(r, &
                        &pool(:, :, mod(r - 1, size(pool, 3)) + 1, h), h == 1)
                end do
            end do
            if( len(self%psrch%message()) == 0 ) call self%psrch%memoize_refs()
        else
            self%psrch => self%pftc
        endif
        if( len(self%psrch%message()) == 0 ) call set_particles(self%psrch, self%pids, self%ctf, self%x)
        if( len(self%psrch%message()) > 0 )then
            msg = 'the map path''s host calculator: '//self%psrch%message()
            return
        endif
        self%pmaps => self%pftc
        if( self%refine == 'map' ) self%pmaps => self%psrch
        allocate(self%shsig(size(self%pids)))
        self%shsig = WORKFLOW_MATCH_SHSIG
        ! the disk case: no particle is centred yet, so each is screened on the disk under the map's prior
        if( self%screen == 'disk' ) self%shsig = -1._real32
        do i = 1, size(self%pids)
            self%temps(i) = real(self%params%prob_beta * real(posterior_temperature(self%psrch%wsqsum_ptcl_band( &
                &self%pids(i), cfg%ws%kto), cfg%ws%pftsz), real64), real32)
        end do
    end subroutine prepare_map_path

    ! the particles pids read and prepared on a calculator (each CTF before its section), then memoized; a refusal
    ! in the calculator's message
    subroutine set_particles( calc, pids, ctf, x )
        type(polarft_calc), intent(inout) :: calc
        integer,            intent(in)    :: pids(:)
        real(real32),       intent(in)    :: ctf(:,:,:)
        complex(real32),    intent(in)    :: x(:,:,:)
        integer :: i, g
        do i = 1, size(pids)
            g = pids(i)
            call calc%set_eo(g, mod(g, 2) == 1)
            call calc%set_ptcl_ctfmat(g, ctf(:, :, i))
            call calc%set_ptcl_pft(g, x(:, :, i))
            if( len(calc%message()) > 0 ) return
        end do
        call calc%memoize_ptcls()
    end subroutine set_particles

    ! the part's particles: ring, CTF in [0.2, 1), temperature, from the seed of each particle's global index; under a
    ! map path the reference shifted by a shift drawn in the window search's limits (trs on each axis, so some lie
    ! beyond the window map's disk) after the other draws (the oracle's phase); in the disk case by a shift drawn
    ! from the map's prior instead, a normal of shift_sigma on each axis cut at the disk's radius
    subroutine make_particles( self, cfg, pool )
        class(wf_match),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        complex(real64),    intent(in)    :: pool(:,:,:,:)
        real(real64), parameter      :: TWOPI = 2._real64 * acos(-1._real64)
        real(real32),    allocatable :: re(:,:), noise(:,:,:)
        complex(real64), allocatable :: z(:)
        real(real32)                 :: u(2)
        real(real64)                 :: amp, arg, theta, sigma_px, disk, rad
        integer                      :: nk, n, nrots, npart, g, i, h, src, shift, k, j
        logical                      :: l_disk
        nk    = size(pool, 2)
        n     = cfg%ws%pftsz
        nrots = 2 * n
        npart = cfg%hi - cfg%lo + 1
        allocate(self%x(n, nk, npart), self%ctf(n, nk, npart), self%temps(npart), re(n, nk), noise(n, nk, 2), z(nrots))
        if( map_path(self) ) allocate(self%plant(2, npart))
        l_disk   = map_path(self) .and. self%screen == 'disk'
        sigma_px = real(WORKFLOW_MATCH_SHIFT_SIGMA, real64) / real(WORKFLOW_MATCH_SMPD, real64)
        disk     = real(disk_radius_px(WORKFLOW_MATCH_SHIFT_SIGMA, WORKFLOW_MATCH_SMPD, cfg%ws%box), real64)
        do g = cfg%lo, cfg%hi
            i     = g - cfg%lo + 1
            h     = merge(1, 2, mod(g, 2) == 1)
            src   = mod(7 * g, size(pool, 3)) + 1
            shift = mod(13 * g, nrots)
            call set_fixed_seed(WORKFLOW_MATCH_SEED + g)
            call seeded_random(re)
            call seeded_random(noise)
            if( map_path(self) )then
                call seeded_random(u)
                self%plant(:, i) = WORKFLOW_MATCH_TRS * (2._real32 * u - 1._real32)
                if( l_disk )then
                    ! Box and Muller's pair of normals from the draw, drawn again while it falls beyond the disk
                    do
                        rad = sigma_px * sqrt(-2._real64 * log(max(real(u(1), real64), tiny(1._real64))))
                        if( rad <= disk ) exit
                        call seeded_random(u)
                    end do
                    self%plant(:, i) = real(rad * [cos(TWOPI * real(u(2), real64)), sin(TWOPI * real(u(2), real64))], &
                        &real32)
                endif
            endif
            self%ctf(:, :, i) = real(0.2_real64 + 0.8_real64 * real(re, real64), real32)
            do k = 1, nk
                amp = exp(-real(k - 1, real64) / real(max(1, nk / 2), real64))
                z(1:n)       = pool(:, k, src, h)
                z(n+1:nrots) = conjg(pool(:, k, src, h))
                if( map_path(self) )then
                    do j = 1, nrots
                        theta = TWOPI * real(j - 1, real64) / real(nrots, real64)
                        arg   = TWOPI * real(cfg%ws%kfrom + k - 1, real64) / real(cfg%ws%box, real64) * &
                            &(real(self%plant(1, i), real64) * sin(theta) - real(self%plant(2, i), real64) * cos(theta))
                        z(j)  = z(j) * cmplx(cos(arg), sin(arg), real64)
                    end do
                endif
                do j = 1, n
                    self%x(j, k, i) = cmplx(real(self%ctf(j, k, i), real64) * z(1 + mod(j - 1 - shift + nrots, nrots)) &
                        &+ 0.3_real64 * amp * cmplx(real(2 * noise(j, k, 1) - 1, real64), real(2 * noise(j, k, 2) - 1, &
                        &real64), real64), kind=real32)
                end do
            end do
            self%temps(i) = 1._real32
        end do
    end subroutine make_particles

    pure module integer function match_nstages( self )
        class(wf_match), intent(in) :: self
        match_nstages = size(STAGES)
        if( map_path(self) ) match_nstages = size(STAGES_MAP)
    end function match_nstages

    ! whether the workflow runs the map path (refine= other than none)
    pure logical function map_path( self )
        class(wf_match), intent(in) :: self
        map_path = .false.
        if( allocated(self%refine) ) map_path = self%refine /= 'none'
    end function map_path

    module function match_stage_name( self, k ) result(s)
        class(wf_match), intent(in) :: self
        integer,         intent(in) :: k
        character(len=:), allocatable :: s
        if( map_path(self) )then
            s = trim(STAGES_MAP(k))
        else
            s = trim(STAGES(k))
        endif
    end function match_stage_name

    module subroutine match_stage( self, cfg, k )
        class(wf_match),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
        integer :: i, j, kk
        if( len(self%msg) > 0 ) return
        ! under a map path stages 3 and 4 are the screen and the refinement, and the assignment is the fifth
        kk = k
        if( map_path(self) )then
            select case( k )
                case( 3 )
                    call screen_stage(self)
                    return
                case( 4 )
                    call refine_stage(self)
                    return
                case( 5 )
                    kk = 3
            end select
        endif
        select case( kk )
            case( 1 )
                ! the part's particles read and prepared, then memoized (and on the searches' host calculator)
                call set_particles(self%pftc, self%pids, self%ctf, self%x)
                if( len(self%pftc%message()) > 0 ) self%msg = 'match: memoize_ptcls: '//self%pftc%message()
                if( len(self%msg) == 0 .and. associated(self%psrch) )then
                    if( .not. associated(self%psrch, self%pftc) )then
                        call set_particles(self%psrch, self%pids, self%ctf, self%x)
                        if( len(self%psrch%message()) > 0 ) self%msg = 'match: memoize_ptcls (searches): '// &
                            &self%psrch%message()
                    endif
                endif
            case( 2 )
                select case( self%form )
                    case( 'pairs' )
                        ! under the agreement the dense table first, which the listed pairs are judged against
                        if( cfg%l_agree )then
                            call dense_fill(self)
                            if( len(self%msg) > 0 ) return
                            call self%tab%batch_entries(self%dists, self%irots, self%order)
                            call self%tab%batch_full_rows(self%rows)
                        endif
                        call score_pairs(self, cfg)
                    case( 'greedy', 'shc' )
                        self%os%ref(self%pids) = self%prev
                        call self%bat%srch_batch(self%os)
                        if( len(self%bat%message()) > 0 ) self%msg = 'match: srch_batch: '//self%bat%message()
                    case default
                        call dense_fill(self)
                end select
            case default
                select case( self%form )
                    case( 'pairs' )
                        ! each particle's best listed pair
                        do i = 1, size(self%pids)
                            self%best(i) = self%kept(minloc(self%pdists(:, i), dim=1), i)
                        end do
                    case( 'greedy', 'shc' )
                        self%best = self%os%ref(self%pids)
                        if( cfg%l_agree .and. cfg%l_gpu ) call self%bat%batch_table(self%tscores, self%tirots)
                    case default
                        ! the entries, the prefix's mask on them, and each particle's best pair (its smallest drawn
                        ! distance; the first reference on a tie)
                        call self%tab%batch_entries(self%dists, self%irots, self%order)
                        if( cfg%l_agree ) call self%tab%batch_full_rows(self%rows)
                        if( self%form == 'prefix' )then
                            if( cfg%l_agree )then
                                self%ddists = self%dists
                                self%dirots = self%irots
                            endif
                            call keyed_lists(self, cfg%nthr)
                            call prefix_mask(self, cfg%nthr)
                        endif
                        do j = 1, size(self%order)
                            self%best(self%order(j)) = minloc(self%dists(:, j), dim=1)
                        end do
                end select
        end select
    end subroutine match_stage

    ! SIMPLE's screen of every particle of the fill on the maps' calculator: the maps' stage seconds (construction,
    ! mode, width, copy-out) and the maps made, of this pass
    subroutine screen_stage( self )
        class(wf_match), intent(inout) :: self
        integer(int64) :: n0(2), n1(2), sc(2)
        real(real64)   :: t0(4), s(3)
        t0 = self%pmaps%shiftmap_seconds()
        call self%tab%map_path_profile(n0(1), n0(2), sc, s)
        call self%tab%screen_batch()
        if( len(self%tab%message()) > 0 )then
            self%msg = 'match: screen_batch: '//self%tab%message()
            return
        endif
        call self%tab%map_path_profile(n1(1), n1(2), sc, s)
        self%map_s = self%pmaps%shiftmap_seconds() - t0
        self%nmaps = n1(1) - n0(1)
    end subroutine screen_stage

    ! the refinement of every particle's best in their cells on the host team: the searches, their scans (all, the
    ! solver's) and seconds (the scans, the solver's, the solver with them), and the refined entries, of this pass
    subroutine refine_stage( self )
        class(wf_match), intent(inout) :: self
        integer(int64) :: n0(2), n1(2), sc0(2), sc1(2)
        real(real64)   :: s0(3), s1(3)
        call self%tab%map_path_profile(n0(1), n0(2), sc0, s0)
        call self%tab%refine_batch()
        if( len(self%tab%message()) > 0 )then
            self%msg = 'match: refine_batch: '//self%tab%message()
            return
        endif
        call self%tab%map_path_profile(n1(1), n1(2), sc1, s1)
        self%nsrch    = n1(2) - n0(2)
        self%scans    = sc1 - sc0
        self%srch_s   = s1 - s0
        self%nrefined = sum(self%tab%batch_nrefined)
    end subroutine refine_stage

    ! the device's queue complete (the fill collects its blocks, so this waits for nothing the host needs)
    module subroutine match_settle( self, cfg )
        class(wf_match),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        if( cfg%l_gpu ) call mlx_synchronize()
    end subroutine match_settle

    module subroutine match_units( self, cfg, n, unit )
        class(wf_match),               intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
        n    = real(size(self%pids), real64) * real(cfg%ws%nrefs, real64)
        if( self%form == 'pairs' ) n = real(size(self%pids), real64) * real(self%bound, real64)
        unit = 'pairs'
    end subroutine match_units

    module subroutine match_context( self, cfg, rec )
        class(wf_match),    intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
        character(len=32) :: b
        integer           :: h
        select case( self%form )
            case( 'pairs' )
                if( cfg%l_gpu )then
                    call rec%add('forms', 'MLX backend: the pair-list kernel and the fused tail on each particle''s '// &
                        &'listed classes, blocks of '//itoa_m(gpu_block(self, cfg))//' particles, one in flight')
                else
                    call rec%add('forms', 'host route: SIMPLE''s block kernel in single precision, one particle and '// &
                        &'its listed classes a block under the team, FFTW''s inverse transform (l_fft)')
                endif
            case( 'greedy', 'shc' )
                if( cfg%l_gpu )then
                    call rec%add('forms', 'MLX backend: strategy3D_batch, the device''s reduction '//self%form//', '// &
                        &'blocks of '//itoa_m(gpu_block(self, cfg))//' particles, one in flight')
                else
                    call rec%add('forms', 'host route: strategy3D_batch, the strategy '//self%form//' of every '// &
                        &'particle under the team')
                endif
            case default
                if( cfg%l_gpu )then
                    call rec%add('forms', 'MLX backend: the fused tail, tiles of '//itoa_m(gpu_tile(cfg, 1))// &
                        &' particles x '//itoa_m(gpu_tile(cfg, 2))//' references, blocks of '// &
                        &itoa_m(gpu_block(self, cfg))//' particles, one in flight')
                else
                    call rec%add('forms', 'host route: SIMPLE''s block kernel in single precision, blocks of '// &
                        &itoa_m(PFTC_BLOCK_NB)//' particles under the team, FFTW''s inverse transform (l_fft)')
                endif
        end select
        if( cfg%l_form )then
            if( self%bound > 0 )then
                call rec%add('form', self%form//' keep='//itoa_m(cfg%keep))
                call rec%add('kept', itoa_m(self%bound)//' of '//itoa_m(cfg%ws%nrefs)//' classes a particle, '// &
                    &'the keyed order with the previous class last')
            else
                call rec%add('form', self%form)
            endif
        endif
        call rec%add('memoization', 'host code in both modes: '//trim(merge('FFTW''s forward transforms (l_fft)', &
            &'the toy''s direct sums            ', self%params%l_fft)))
        call rec%add('references', itoa_m(cfg%ws%nrefs)//' per half, one state')
        call rec%add('rings', 'pftsz '//itoa_m(cfg%ws%pftsz)//', shells '//itoa_m(cfg%ws%kfrom)//' to '// &
            &itoa_m(cfg%ws%kto))
        call rec%add('particles', itoa_m(size(self%pids))//' of '//itoa_m(cfg%ws%nwork))
        if( cfg%ws%box == 160 )then
            write(b, '(es14.6)') WORKFLOW_REF_MATCH
            call rec%add('reference fill_tab', trim(adjustl(b))//' thread-seconds per pair')
        endif
        write(b, '(es14.6)') real(size(self%pids), real64) * real(merge(self%bound, cfg%ws%nrefs, &
            &self%form == 'pairs'), real64)
        call rec%add('units fill_tab', trim(adjustl(b))//' pairs')
        if( map_path(self) ) call map_context(self, cfg, rec)
        h = 0
        if( allocated(self%best) ) h = count(self%best == 1)
        call rec%add('best pair is reference 1', itoa_m(h)//' particles')
    end subroutine match_context

    ! the map path's lines: its layout and constants, and the last pass's counts a particle, scans and seconds under
    ! the names of SIMPLE's record (thread-seconds where the team ran them)
    subroutine map_context( self, cfg, rec )
        class(wf_match),    intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
        real(real64) :: np
        np = real(max(1, size(self%pids)), real64)
        if( .not. cfg%l_gpu )then
            call rec%add('map path', 'refine='//self%refine//', layout L0: rows, maps and searches on the host')
        else if( self%refine == 'map' )then
            call rec%add('map path', 'refine='//self%refine//', layout L1: rows on the device, maps and searches on '// &
                &'the host')
        else if( self%refine == 'joint_rows' )then
            call rec%add('map path', 'refine='//self%refine//', layout L4: rows on the device, the screen by its '// &
                &'rows of shifted particles and the window''s searches by its patches of shifted references (the '// &
                &'disk''s on the host)')
        else if( self%refine == 'map_rows' )then
            call rec%add('map path', 'refine='//self%refine//', layout L3: rows on the device and the screen by its '// &
                &'rows of shifted particles, searches on the host')
        else
            call rec%add('map path', 'refine='//self%refine//', layout L2: rows and maps on the device, searches on '// &
                &'the host')
        endif
        call rec%add('map path model', 'projs_ns '//itoa_m(WORKFLOW_MATCH_PROJS_NS)//', trs '//es_m(real( &
            &WORKFLOW_MATCH_TRS, real64))//' px, shift_sigma '//es_m(real(WORKFLOW_MATCH_SHIFT_SIGMA, real64))// &
            &' A, smpd '//es_m(real(WORKFLOW_MATCH_SMPD, real64))//' A, prior width '//es_m(real(WORKFLOW_MATCH_SHSIG, &
            &real64))//' px (the window), prob_beta '//es_m(self%params%prob_beta))
        if( self%screen == 'disk' ) call rec%add('map path screen', 'the disk: no particle centred yet (prior width '// &
            &'below zero), each under the map''s prior, its shift drawn from that prior')
        call rec%add('maps a particle', es_m(real(self%nmaps, real64) / np))
        call rec%add('searches a particle', es_m(real(self%nsrch, real64) / np))
        call rec%add('refined entries a particle', es_m(real(self%nrefined, real64) / np))
        call rec%add('fill search scans', itoa_m(int(self%scans(1))))
        call rec%add('fill scans inside the solver', itoa_m(int(self%scans(2))))
        call rec%add('scans a search', es_m(real(self%scans(1), real64) / real(max(1_int64, self%nsrch), real64))// &
            &' (SIMPLE''s simulated run: 5.1)')
        call rec%add('fill scans (thread-s)', es_m(self%srch_s(1)))
        call rec%add('fill solver scans (thread-s)', es_m(self%srch_s(2)))
        call rec%add('fill solver alone (thread-s)', es_m(self%srch_s(3) - self%srch_s(2)))
        if( .not. associated(self%pmaps, self%pftc) .or. .not. cfg%l_gpu )then
            call rec%add('screen construction (thread-s)', es_m(self%map_s(1)))
            call rec%add('screen selection (thread-s)', es_m(self%map_s(2)))
            call rec%add('screen reduction (thread-s)', es_m(self%map_s(3)))
        endif
    end subroutine map_context

    ! the two routes' outputs as the form promises: the rows of the dense table (dense, prefix, pairs) and the
    ! form's own gates (the prefix's set, order and mask; the pair lists and their entries; the classic reductions'
    ! decisions under the near-tie rule)
    module subroutine match_agree( self, other, msg )
        class(wf_match),               intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
        msg = 'the GPU route is not a match workflow'
        select type( other )
            type is( wf_match )
                msg = ''
                if( self%bound > 0 ) call bound_gate(msg)
                select case( self%form )
                    case( 'greedy', 'shc' )
                        call decisions_gate(self, other, msg)
                        return
                end select
                if( .not. all(self%order == other%order) )then
                    msg = 'the two routes walk the batch in other orders'
                    return
                endif
                call rows_gate(self, other, msg)
                if( self%form == 'prefix' ) call prefix_gates(self, other, msg)
                if( self%form == 'pairs' ) call pairs_gates(self, other, msg)
        end select
    end subroutine match_agree

    ! the CPU route's dense rows (self) and the GPU's (other) within the sum of the two routes' frozen bounds (each
    ! POLAR_ROW_FACTOR times the CPU calibration's e_cpu), every entry valid or invalid on both, and each route's
    ! draws on its own rows; the pairs whose minimising or drawn rotation differs are reported. The particles are
    ! compared ROWS_CHUNK at a time (the largest error and the counts combine exactly), so that no copy of the
    ! whole table in double precision is made
    subroutine rows_gate( self, other, msg )
        class(wf_match),               intent(in)    :: self
        type(wf_match),                intent(in)    :: other
        character(len=:), allocatable, intent(inout) :: msg
        integer, parameter    :: ROWS_CHUNK = 256
        type(polar_row_check) :: chk, c
        real(real64)          :: bound
        integer               :: j0, j1, nd(2), ndiff
        bound = row_bound()
        nd    = 0
        ndiff = 0
        do j0 = 1, size(self%order), ROWS_CHUNK
            j1 = min(size(self%order), j0 + ROWS_CHUNK - 1)
            call agree_chunk(self, other, [j0, j1], c, nd)
            chk%err        = max(chk%err, c%err)
            chk%argmin_off = chk%argmin_off + c%argmin_off
            chk%valid_off  = chk%valid_off + c%valid_off
            chk%npairs     = chk%npairs + c%npairs
            ndiff          = ndiff + c%draws_bad
        end do
        write(*,'(a,es10.3,a,es10.3,a,i0,a,i0,a,i0,a,i0,a,i0)') '    rows differ by ', chk%err, ' (bound ', bound, &
            &'), minimising rotation in ', chk%argmin_off, ', drawn rotation in ', ndiff, ' of ', chk%npairs, &
            &' pairs; draws off their own rows: cpu ', nd(1), ', gpu ', nd(2)
        if( chk%valid_off > 0 ) msg = msg//' entries of other validity: '//itoa_m(chk%valid_off)
        if( .not. chk%err <= bound ) msg = msg//' rows beyond the bound'
        if( any(nd > 0) ) msg = msg//' draws off their rows'
        if( count(self%dists < POLAR_DIST_VALID) == 0 ) msg = msg//' no valid entry'
    end subroutine rows_gate

    ! the columns jj(1)..jj(2) of the batch: the GPU's rows against the CPU's (chk, its draws_bad the drawn
    ! rotations that differ), and the draws off each route's own rows added to nd (cpu, gpu); the dense entries are
    ! those before a mask where the form masks them
    subroutine agree_chunk( self, other, jj, chk, nd )
        class(wf_match),       intent(in)    :: self
        type(wf_match),        intent(in)    :: other
        integer,               intent(in)    :: jj(2)
        type(polar_row_check), intent(out)   :: chk
        integer,               intent(inout) :: nd(2)
        type(polar_table_entries) :: ent
        real(real32), allocatable :: u(:,:)
        integer,      allocatable :: ic(:,:)
        integer                   :: j, r
        allocate(u(size(self%dists, 1), jj(2) - jj(1) + 1))
        do j = jj(1), jj(2)
            do r = 1, size(self%dists, 1)
                u(r, j - jj(1) + 1) = real(polar_keyed_u(WORKFLOW_MATCH_SEED, self%pids(self%order(j)), r), real32)
            end do
        end do
        call dense_entries(other, jj, ent)
        ic    = ent%irots
        chk   = polar_compare_rows(real(self%rows(:, :, jj(1):jj(2)), real64), ent)
        nd(2) = nd(2) + polar_draws_off(ent, self%temps(self%order(jj(1):jj(2))), u)
        call dense_entries(self, jj, ent)
        chk%draws_bad = count(ent%irots /= ic)
        nd(1) = nd(1) + polar_draws_off(ent, self%temps(self%order(jj(1):jj(2))), u)
    end subroutine agree_chunk

    ! a route's dense entries and rows of the columns jj(1)..jj(2): before the prefix's mask where it has one
    subroutine dense_entries( w, jj, ent )
        type(wf_match),            intent(in)  :: w
        integer,                   intent(in)  :: jj(2)
        type(polar_table_entries), intent(out) :: ent
        if( allocated(w%ddists) )then
            ent%dists = w%ddists(:, jj(1):jj(2))
            ent%irots = w%dirots(:, jj(1):jj(2))
        else
            ent%dists = w%dists(:, jj(1):jj(2))
            ent%irots = w%irots(:, jj(1):jj(2))
        endif
        ent%rows = w%rows(:, :, jj(1):jj(2))
    end subroutine dense_entries

    ! the frozen row bound of the two routes: the sum of their bounds, each POLAR_ROW_FACTOR times e_cpu
    pure real(real64) function row_bound()
        row_bound = 2._real64 * POLAR_ROW_FACTOR * POLAR_FIXTURE_ERR_CPU
    end function row_bound

    ! the prefix's length against an independent integer rounding of ncls x keep / 100 for every bank of 1 to 500
    ! classes and every keep of 1 to 100, and the lengths of the table's settings printed
    subroutine bound_gate( msg )
        character(len=:), allocatable, intent(inout) :: msg
        integer, parameter :: NCLS(3) = [100, 200, 500], KEEPS(5) = [1, 5, 10, 25, 50]
        integer            :: n, kp, nbad, ref
        nbad = 0
        do n = 1, 500
            do kp = 1, 100
                ref = max(2, (2 * n * kp + 100) / 200)
                if( match_bound(n, kp) /= ref ) nbad = nbad + 1
            end do
        end do
        do n = 1, size(NCLS)
            write(*,'(a,i0,a,5(i0,1x))') '    bound at ', NCLS(n), ' classes, keep 1 5 10 25 50: ', &
                &(match_bound(NCLS(n), KEEPS(kp)), kp = 1, size(KEEPS))
        end do
        write(*,'(a,i0,a)') '    bound gate: ', nbad, ' of 50000 (classes, keep) differ from the integer rounding'
        if( nbad > 0 .or. match_bound(100, 1) /= 2 ) msg = msg//' bound gate'
    end subroutine bound_gate

    ! the prefix's gates on each route: its kept set the set an independent count of the oracle's variates gives
    ! (the kept-set gate), the previous class kept only when the prefix holds every class, and then last (the order
    ! gate), every masked entry the invalid kind (the kind gate), every kept entry the dense entry's bits, and the
    ! two routes' sets equal
    subroutine prefix_gates( self, other, msg )
        class(wf_match),               intent(in)    :: self
        type(wf_match),                intent(in)    :: other
        character(len=:), allocatable, intent(inout) :: msg
        integer :: nset(2), nord(2), nkind(2), nbits(2)
        call prefix_counts(self, nset(1), nord(1), nkind(1), nbits(1))
        call prefix_counts(other, nset(2), nord(2), nkind(2), nbits(2))
        write(*,'(a,8(i0,a))') '    prefix: kept sets off the independent count cpu ', nset(1), ', gpu ', nset(2), &
            &'; previous class out of place ', nord(1), ', ', nord(2), '; masked entries not invalid ', nkind(1), ', ', &
            &nkind(2), '; kept entries not the dense bits ', nbits(1), ', ', nbits(2), ''
        write(*,'(a,i0,a,i0)') '    prefix: particles whose kept set differs between the routes ', &
            &count(any(self%kept /= other%kept, dim=1)), ' of ', size(self%pids)
        if( any(nset > 0) ) msg = msg//' kept-set gate'
        if( any(nord > 0) ) msg = msg//' order gate'
        if( any(nkind > 0) ) msg = msg//' kind gate'
        if( any(nbits > 0) ) msg = msg//' kept entries'
        if( any(self%kept /= other%kept) ) msg = msg//' the routes keep other sets'
    end subroutine prefix_gates

    ! one route's counts of the prefix's gates: particles whose kept set is off the independent count, whose
    ! previous class is out of place, masked entries not the invalid kind, kept entries not the dense entry's bits
    subroutine prefix_counts( w, nset, nord, nkind, nbits )
        type(wf_match), intent(in)  :: w
        integer,        intent(out) :: nset, nord, nkind, nbits
        logical, allocatable :: inset(:,:), kmask(:,:)
        integer, allocatable :: col(:)
        integer              :: ncls, i, j, c, ithr, nthr
        ncls = size(w%dists, 1)
        nthr = 1
        !$ nthr = omp_get_max_threads()
        allocate(inset(ncls, nthr), kmask(ncls, nthr))
        col = batch_columns(w)
        nset  = 0
        nord  = 0
        nkind = 0
        nbits = 0
        !$omp parallel do default(shared) private(i, j, c, ithr) schedule(dynamic, 16) proc_bind(close) &
        !$omp reduction(+:nset, nord, nkind, nbits)
        do i = 1, size(w%pids)
            ithr = 1
            !$ ithr = omp_get_thread_num() + 1
            call independent_set(w%pids(i), w%prev(i), match_bound(ncls, w%keep), inset(:, ithr))
            kmask(:, ithr) = .false.
            kmask(w%kept(:, i), ithr) = .true.
            if( any(inset(:, ithr) .neqv. kmask(:, ithr)) .or. size(w%kept, 1) /= match_bound(ncls, w%keep) ) &
                &nset = nset + 1
            if( w%bound < ncls )then
                if( kmask(w%prev(i), ithr) ) nord = nord + 1
            else if( w%kept(ncls, i) /= w%prev(i) )then
                nord = nord + 1
            endif
            j = col(i)
            do c = 1, ncls
                if( kmask(c, ithr) )then
                    if( .not. bits_equal(w%dists(c, j), w%ddists(c, j)) .or. w%irots(c, j) /= w%dirots(c, j) ) &
                        &nbits = nbits + 1
                else if( .not. bits_equal(w%dists(c, j), POLAR_DIST_INVALID) .or. w%irots(c, j) /= 1 )then
                    nkind = nkind + 1
                endif
            end do
        end do
        !$omp end parallel do
    end subroutine prefix_counts

    ! the prefix of particle pid by counting, not sorting: a class other than the previous one is kept when fewer
    ! than bound other classes come before it in the order of the oracle's variates (a tie by the lower index);
    ! the previous class only when the prefix holds every class
    subroutine independent_set( pid, prev, bound, inset )
        integer, intent(in)  :: pid, prev, bound
        logical, intent(out) :: inset(:)
        real(real64) :: uc, ud
        integer      :: c, d, nbefore
        do c = 1, size(inset)
            inset(c) = .false.
            if( c == prev ) cycle
            uc      = polar_keyed_u(WORKFLOW_MATCH_SEED, pid, c)
            nbefore = 0
            do d = 1, size(inset)
                if( d == prev .or. d == c ) cycle
                ud = polar_keyed_u(WORKFLOW_MATCH_SEED, pid, d)
                if( ud < uc .or. (.not. ud > uc .and. d < c) ) nbefore = nbefore + 1
            end do
            inset(c) = nbefore < bound
        end do
        if( bound >= size(inset) ) inset(prev) = .true.
    end subroutine independent_set

    ! the pair lists' gates: each route's lists the prefix's sets (the list gate), each listed pair's entry the
    ! same route's dense row at its drawn rotation within the row bound, of the dense entry's validity (the entry
    ! gate), and the two routes' listed entries against each other within the row bound
    subroutine pairs_gates( self, other, msg )
        class(wf_match),               intent(in)    :: self
        type(wf_match),                intent(in)    :: other
        character(len=:), allocatable, intent(inout) :: msg
        real(real64) :: err(3)
        integer      :: nlist(2), nval(3), nrot(3)
        call list_count(self, nlist(1))
        call list_count(other, nlist(2))
        call entry_dense(self, err(1), nval(1), nrot(1))
        call entry_dense(other, err(2), nval(2), nrot(2))
        call entry_routes(self, other, err(3), nval(3), nrot(3))
        write(*,'(a,i0,a,i0,a,i0,a)') '    pairs: lists off the prefix cpu ', nlist(1), ', gpu ', nlist(2), ' of ', &
            &size(self%pids), ' particles'
        write(*,'(a,3(es10.3,a),3(i0,a),3(i0,a))') '    pairs: listed entries against the dense rows, cpu ', err(1), &
            &', gpu ', err(2), ', the routes against each other ', err(3), ' (relative); other validity ', nval(1), ', ', &
            &nval(2), ', ', nval(3), '; drawn rotation differs from the dense entry''s ', nrot(1), ', ', nrot(2), &
            &', between the routes ', nrot(3), ''
        if( any(nlist > 0) ) msg = msg//' list gate'
        if( .not. all(err(1:2) <= row_bound()) .or. any(nval(1:2) > 0) ) msg = msg//' entry gate'
        if( .not. err(3) <= row_bound() .or. nval(3) > 0 ) msg = msg//' the routes'' listed entries'
    end subroutine pairs_gates

    ! the particles of a route whose list is not the prefix's set (by the independent count) of the length keep=
    ! gives
    subroutine list_count( w, nbad )
        type(wf_match), intent(in)  :: w
        integer,        intent(out) :: nbad
        logical, allocatable :: inset(:,:), kmask(:,:)
        integer              :: ncls, i, ithr, nthr
        ncls = size(w%rows, 2)
        nthr = 1
        !$ nthr = omp_get_max_threads()
        allocate(inset(ncls, nthr), kmask(ncls, nthr))
        nbad = 0
        !$omp parallel do default(shared) private(i, ithr) schedule(dynamic, 16) proc_bind(close) reduction(+:nbad)
        do i = 1, size(w%pids)
            ithr = 1
            !$ ithr = omp_get_thread_num() + 1
            call independent_set(w%pids(i), w%prev(i), match_bound(ncls, w%keep), inset(:, ithr))
            kmask(:, ithr) = .false.
            kmask(w%kept(:, i), ithr) = .true.
            if( any(inset(:, ithr) .neqv. kmask(:, ithr)) .or. size(w%kept, 1) /= match_bound(ncls, w%keep) ) &
                &nbad = nbad + 1
        end do
        !$omp end parallel do
    end subroutine list_count

    ! each listed entry of a route against its dense row at the pair's drawn rotation: the largest difference
    ! relative to the row's largest valid |d|, the pairs whose validity is not the dense entry's, the drawn
    ! rotations that differ from the dense entry's
    subroutine entry_dense( w, err, nval, nrot )
        type(wf_match), intent(in)  :: w
        real(real64),   intent(out) :: err
        integer,        intent(out) :: nval, nrot
        integer, allocatable :: col(:)
        real(real64)         :: dmax
        integer              :: i, q, c, j
        logical              :: vp, vd
        col  = batch_columns(w)
        err  = 0._real64
        nval = 0
        nrot = 0
        do i = 1, size(w%pids)
            j = col(i)
            do q = 1, w%bound
                c  = w%kept(q, i)
                vp = w%pdists(q, i) < POLAR_DIST_VALID
                vd = w%dists(c, j) < POLAR_DIST_VALID
                if( w%pirots(q, i) /= w%irots(c, j) ) nrot = nrot + 1
                if( vp .neqv. vd )then
                    nval = nval + 1
                else if( vp )then
                    dmax = row_dmax(w%rows(:, c, j))
                    if( dmax > 0._real64 ) err = nan_max(err, abs(real(w%pdists(q, i), real64) - &
                        &real(w%rows(w%pirots(q, i), c, j), real64)) / dmax)
                endif
            end do
        end do
    end subroutine entry_dense

    ! the GPU's listed entries (b) against the CPU's (a) where both drew the same rotation: the largest difference
    ! relative to the CPU's dense row's largest valid |d|, the pairs of other validity, the drawn rotations that
    ! differ
    subroutine entry_routes( a, b, err, nval, nrot )
        type(wf_match), intent(in)  :: a, b
        real(real64),   intent(out) :: err
        integer,        intent(out) :: nval, nrot
        integer, allocatable :: col(:)
        real(real64)         :: dmax
        integer              :: i, q, c, j
        logical              :: va, vb
        col  = batch_columns(a)
        err  = 0._real64
        nval = 0
        nrot = 0
        do i = 1, size(a%pids)
            j = col(i)
            do q = 1, a%bound
                c  = a%kept(q, i)
                va = a%pdists(q, i) < POLAR_DIST_VALID
                vb = b%pdists(q, i) < POLAR_DIST_VALID
                if( va .neqv. vb )then
                    nval = nval + 1
                else if( a%pirots(q, i) /= b%pirots(q, i) )then
                    nrot = nrot + 1
                else if( va )then
                    dmax = row_dmax(a%rows(:, c, j))
                    if( dmax > 0._real64 ) err = nan_max(err, abs(real(a%pdists(q, i), real64) - &
                        &real(b%pdists(q, i), real64)) / dmax)
                endif
            end do
        end do
    end subroutine entry_routes

    ! the column of the batch of each particle (in the order of pids)
    function batch_columns( w ) result(col)
        type(wf_match), intent(in) :: w
        integer, allocatable :: col(:)
        integer              :: j
        allocate(col(size(w%pids)))
        do j = 1, size(w%order)
            col(w%order(j)) = j
        end do
    end function batch_columns

    ! the largest valid |d| of a row (0 when none is valid)
    pure real(real64) function row_dmax( row )
        real(real32), intent(in) :: row(:)
        integer :: m
        row_dmax = 0._real64
        do m = 1, size(row)
            if( row(m) < POLAR_DIST_VALID ) row_dmax = nan_max(row_dmax, abs(real(row(m), real64)))
        end do
    end function row_dmax

    ! the classic reductions' decisions: the CPU route's (self) against the GPU's (other) particle by particle; a
    ! difference is admitted as a near-tie when the device's table puts the two picks within POLAR_ROW_FACTOR times
    ! the device's score tolerance (greedy), or holds a class visited no later than either climb's end within it of
    ! the previous class's score (shc); none unexplained, at most NEAR_SHARE of the decisions admitted
    subroutine decisions_gate( self, other, msg )
        class(wf_match),               intent(in)    :: self
        type(wf_match),                intent(in)    :: other
        character(len=:), allocatable, intent(inout) :: msg
        integer,      allocatable :: ord(:)
        real(real64), allocatable :: key(:)
        integer,      allocatable :: wrk(:)
        real(real64)              :: tol, prevs
        integer                   :: i, pid, t, o, j, last, nsame, nnear, nbad, ninpl, ncls
        logical                   :: near, same
        if( .not. allocated(other%tscores) )then
            msg = msg//' no table of the device''s reduction'
            return
        endif
        ncls = size(other%tscores, 1)
        tol  = POLAR_ROW_FACTOR * POLAR_SCORE_TOL_DEV
        allocate(ord(ncls), key(ncls), wrk(ncls))
        nsame = 0
        nnear = 0
        nbad  = 0
        ninpl = 0
        do i = 1, size(self%pids)
            pid  = self%pids(i)
            t    = self%os%ref(pid)
            o    = other%os%ref(pid)
            same = t == o
            if( self%form == 'shc' ) same = same .and. self%os%nevals(pid) == other%os%nevals(pid)
            if( same )then
                nsame = nsame + 1
                if( self%os%inpl(pid) /= other%os%inpl(pid) ) ninpl = ninpl + 1
                cycle
            endif
            near = .false.
            if( self%form == 'greedy' )then
                if( t > 0 .and. o > 0 )then
                    if( other%tirots(t, pid) > 0 .and. other%tirots(o, pid) > 0 ) near = abs(real(other%tscores(t, &
                        &pid), real64) - real(other%tscores(o, pid), real64)) <= tol
                endif
            else
                call keyed_order(pid, self%prev(i), ord, key, wrk)
                prevs = 0._real64
                if( other%tirots(self%prev(i), pid) > 0 ) prevs = max(0._real64, real(other%tscores(self%prev(i), &
                    &pid), real64))
                last = min(ncls, max(self%os%nevals(pid), other%os%nevals(pid)))
                do j = 1, last
                    if( other%tirots(ord(j), pid) == 0 ) cycle
                    if( abs(real(other%tscores(ord(j), pid), real64) - prevs) <= tol ) near = .true.
                end do
            endif
            if( near )then
                nnear = nnear + 1
            else
                nbad = nbad + 1
            endif
        end do
        write(*,'(a,5(i0,a))') '    '//self%form//': decisions ', size(self%pids), ', the same ', nsame, &
            &' (in-plane rotation differs in ', ninpl, '), near-ties admitted ', nnear, ', unexplained ', nbad, ''
        if( nbad > 0 ) msg = msg//' unexplained decisions'
        if( real(nnear, real64) > NEAR_SHARE * real(size(self%pids), real64) ) msg = msg//' near-ties beyond the share'
    end subroutine decisions_gate

    ! the form's setting: every particle's previous class; the prefix's length and lists; the pair list's
    ! entries and the kernel's refusal; the classic batch with its keys and blocks
    subroutine prepare_form( self, cfg, msg )
        class(wf_match),               intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(inout) :: msg
        integer :: npart, ncls, i, r, red
        if( len(msg) > 0 ) return
        npart = size(self%pids)
        ncls  = cfg%ws%nrefs
        allocate(self%prev(npart))
        do i = 1, npart
            self%prev(i) = 1 + mod(7 * self%pids(i) + WORKFLOW_MATCH_SEED, ncls)
        end do
        select case( self%form )
            case( 'prefix', 'pairs' )
                self%keep  = cfg%keep
                self%bound = match_bound(ncls, cfg%keep)
                allocate(self%kept(self%bound, npart))
                if( self%form == 'pairs' )then
                    allocate(self%pdists(self%bound, npart), self%pirots(self%bound, npart))
                    if( cfg%l_gpu )then
                        if( .not. pair_kernel_builds() ) msg = 'the match workflow: form=pairs: MLX refuses the '// &
                            &'pair-list kernel here'
                    endif
                endif
            case( 'greedy', 'shc' )
                red = merge(STRATEGY3D_REDUCE%greedy, STRATEGY3D_REDUCE%shc, self%form == 'greedy')
                allocate(self%os%ref(cfg%hi))
                self%os%ref = 0
                call self%bat%new(self%params, self%pftc, self%pids, red)
                if( len(self%bat%message()) == 0 ) call self%bat%set_draw_keys(WORKFLOW_MATCH_SEED, [(r, r = 1, ncls)])
                if( len(self%bat%message()) == 0 .and. cfg%l_gpu ) call self%bat%set_fill_options(gpu_block(self, &
                    &cfg), 1, cfg%l_agree)
                if( len(self%bat%message()) > 0 ) msg = 'the match workflow: strategy3D_batch: '//self%bat%message()
        end select
    end subroutine prepare_form

    ! the prefix's length: max(2, nint(ncls keep / 100))
    pure integer function match_bound( ncls, keep )
        integer, intent(in) :: ncls, keep
        match_bound = max(2, nint(real(ncls, real64) * real(keep, real64) / 100._real64))
    end function match_bound

    ! the dense block fill of the part's particles
    subroutine dense_fill( self )
        class(wf_match), intent(inout) :: self
        call self%tab%fill_tab_range(1, size(self%pids))
        if( len(self%tab%message()) > 0 ) self%msg = 'match: fill_tab_range: '//self%tab%message()
    end subroutine dense_fill

    ! the classes of every particle in the keyed order, the order of the oracle's variates of (seed, particle,
    ! class) with the previous class last: ord (classes), with the variates key and the work wrk (classes)
    subroutine keyed_order( pid, prev, ord, key, wrk )
        integer,      intent(in)  :: pid, prev
        integer,      intent(out) :: ord(:)
        real(real64), intent(out) :: key(:)
        integer,      intent(out) :: wrk(:)
        integer :: n, m, c, w, lo, mid, hi, i, j, k
        n = size(ord)
        m = 0
        do c = 1, n
            key(c) = polar_keyed_u(WORKFLOW_MATCH_SEED, pid, c)
            if( c == prev ) cycle
            m      = m + 1
            ord(m) = c
        end do
        ! a stable bottom-up merge of the classes by their variates
        w = 1
        do
            if( w >= m ) exit
            do lo = 1, m, 2 * w
                mid = min(lo + w - 1, m)
                hi  = min(lo + 2 * w - 1, m)
                if( mid >= hi ) cycle
                i = lo
                j = mid + 1
                do k = lo, hi
                    if( j > hi )then
                        wrk(k) = ord(i)
                        i      = i + 1
                    else if( i > mid )then
                        wrk(k) = ord(j)
                        j      = j + 1
                    else if( key(ord(j)) < key(ord(i)) )then
                        wrk(k) = ord(j)
                        j      = j + 1
                    else
                        wrk(k) = ord(i)
                        i      = i + 1
                    endif
                end do
                ord(lo:hi) = wrk(lo:hi)
            end do
            w = 2 * w
        end do
        ord(n) = prev
    end subroutine keyed_order

    ! every particle's prefix: the first bound classes of its keyed order, by a team of nthr threads
    subroutine keyed_lists( self, nthr )
        class(wf_match), intent(inout) :: self
        integer,         intent(in)    :: nthr
        integer,      allocatable :: ord(:,:), wrk(:,:)
        real(real64), allocatable :: key(:,:)
        integer                   :: ncls, i, ithr
        ncls = self%pftc%get_nrefs()
        allocate(ord(ncls, nthr), wrk(ncls, nthr), key(ncls, nthr))
        !$omp parallel do num_threads(nthr) default(shared) private(i, ithr) schedule(static) proc_bind(close)
        do i = 1, size(self%pids)
            ithr = 1
            !$ ithr = omp_get_thread_num() + 1
            call keyed_order(self%pids(i), self%prev(i), ord(:, ithr), key(:, ithr), wrk(:, ithr))
            self%kept(:, i) = ord(1:self%bound, ithr)
        end do
        !$omp end parallel do
    end subroutine keyed_lists

    ! the prefix's mask on the dense entries: every class outside a particle's prefix the invalid entry (the
    ! invalid distance, rotation 1), by a team of nthr threads
    subroutine prefix_mask( self, nthr )
        class(wf_match), intent(inout) :: self
        integer,         intent(in)    :: nthr
        logical, allocatable :: inp(:,:)
        integer              :: j, i, c, ithr
        allocate(inp(size(self%dists, 1), nthr))
        !$omp parallel do num_threads(nthr) default(shared) private(j, i, c, ithr) schedule(static) proc_bind(close)
        do j = 1, size(self%order)
            ithr = 1
            !$ ithr = omp_get_thread_num() + 1
            i = self%order(j)
            inp(:, ithr) = .false.
            inp(self%kept(:, i), ithr) = .true.
            do c = 1, size(self%dists, 1)
                if( inp(c, ithr) ) cycle
                self%dists(c, j) = POLAR_DIST_INVALID
                self%irots(c, j) = 1
            end do
        end do
        !$omp end parallel do
    end subroutine prefix_mask

    ! the prefix's pairs alone: on the host a block of one particle and its list a thread, on the GPU the pair-list
    ! kernel on blocks of one half; the entries (prefix place, particle) in pdists and pirots
    subroutine score_pairs( self, cfg )
        class(wf_match),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer :: i
        call keyed_lists(self, cfg%nthr)
        ! the pair-list kernel keeps no rows, and the host's blocks of one particle need none
        call self%pftc%set_block_options(.false., .false.)
        if( .not. cfg%l_gpu )then
            call self%pftc%check_block_work(cfg%nthr)
            if( len(self%pftc%message()) > 0 )then
                self%msg = 'match: pairs: '//self%pftc%message()
                return
            endif
            !$omp parallel do num_threads(cfg%nthr) default(shared) private(i) schedule(dynamic) proc_bind(close)
            do i = 1, size(self%pids)
                call self%pftc%score_block_posterior(1, self%pids(i:i), self%bound, self%kept(:, i), self%temps(i:i), &
                    &self%pdists(:, i:i), self%pirots(:, i:i))
            end do
            !$omp end parallel do
            return
        endif
        call pairs_gpu(self, cfg)
    end subroutine score_pairs

    ! the GPU's pair lists: the particles of each half in blocks of at most the device's block, each block's lists
    ! one after the other with their keyed variates, one block in flight
    subroutine pairs_gpu( self, cfg )
        class(wf_match),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,      allocatable :: cols(:), ptr(:), irefs(:), ir(:,:)
        real(real32), allocatable :: u(:,:), d(:,:)
        integer                   :: half, i, j0, j1, nb, b, q, nbd, np
        nbd = gpu_block(self, cfg)
        np  = self%bound
        do half = 1, 2
            cols = pack([(i, i = 1, size(self%pids))], [(self%pftc%ptcl_iseven(self%pids(i)) .eqv. (half == 1), &
                &i = 1, size(self%pids))])
            do j0 = 1, size(cols), nbd
                j1    = min(size(cols), j0 + nbd - 1)
                nb    = j1 - j0 + 1
                ptr   = [(1 + (b - 1) * np, b = 1, nb + 1)]
                irefs = reshape(self%kept(:, cols(j0:j1)), [nb * np])
                allocate(u(1, nb * np), d(1, nb * np), ir(1, nb * np))
                !$omp parallel do num_threads(cfg%nthr) default(shared) private(b, q) schedule(static) proc_bind(close)
                do b = 1, nb
                    do q = 1, np
                        u(1, (b - 1) * np + q) = real(keyed_variate(WORKFLOW_MATCH_SEED, self%pids(cols(j0 + b - 1)), &
                            &self%kept(q, cols(j0 + b - 1))), real32)
                    end do
                end do
                !$omp end parallel do
                call self%pftc%set_block_pairs(ptr, irefs)
                if( len(self%pftc%message()) == 0 ) call self%pftc%set_block_variates(u)
                if( len(self%pftc%message()) == 0 ) call self%pftc%submit_block(1, nb, self%pids(cols(j0:j1)), &
                    &self%temps(cols(j0:j1)))
                if( len(self%pftc%message()) == 0 ) call self%pftc%collect_block(1, d, ir)
                if( len(self%pftc%message()) > 0 )then
                    self%msg = 'match: pairs: '//self%pftc%message()
                    return
                endif
                do b = 1, nb
                    self%pdists(:, cols(j0 + b - 1)) = d(1, (b - 1) * np + 1:b * np)
                    self%pirots(:, cols(j0 + b - 1)) = ir(1, (b - 1) * np + 1:b * np)
                end do
                if( allocated(u) ) deallocate(u)
                deallocate(d, ir)
            end do
        end do
    end subroutine pairs_gpu

    module subroutine match_kill( self )
        class(wf_match), intent(inout) :: self
        call self%tab%kill()
        call self%bat%kill()
        if( associated(self%psrch) )then
            if( .not. associated(self%psrch, self%pftc) )then
                call self%psrch%kill()
                deallocate(self%psrch)
            endif
            nullify(self%psrch)
        endif
        nullify(self%pmaps)
        if( associated(self%pftc) )then
            call self%pftc%kill()
            deallocate(self%pftc)
        endif
        if( allocated(self%x) ) deallocate(self%x)
        if( allocated(self%ctf) ) deallocate(self%ctf)
    end subroutine match_kill

    ! the device's block of particles: the larger half of the part, at most the size's batch where it sets one
    pure integer function gpu_block( self, cfg )
        class(wf_match),    intent(in) :: self
        type(workflow_cfg), intent(in) :: cfg
        gpu_block = max(count(mod(self%pids, 2) == 1), count(mod(self%pids, 2) == 0))
        if( cfg%ws%batch > 0 ) gpu_block = min(gpu_block, cfg%ws%batch)
        gpu_block = max(1, gpu_block)
    end function gpu_block

    ! the GPU's tile plan, particles (which = 1) or references (2): the workflow's own, or a 2D size's (its particle
    ! tile, the bank as the reference tile)
    pure integer function gpu_tile( cfg, which )
        type(workflow_cfg), intent(in) :: cfg
        integer,            intent(in) :: which
        if( cfg%ws%rtile > 0 )then
            gpu_tile = merge(WORKFLOW_MATCH2D_BT, cfg%ws%rtile, which == 1)
        else
            gpu_tile = merge(WORKFLOW_MATCH_BT, WORKFLOW_MATCH_RT, which == 1)
        endif
    end function gpu_tile

    ! the device's map stages timed apart (refine=map_device: each stage evaluated), the profile pass's rows (under
    ! refine=map the host's stages, which are always timed, in thread-seconds)
    module subroutine match_parts( self, l_on )
        class(wf_match), intent(inout) :: self
        logical,         intent(in)    :: l_on
        if( .not. map_path(self) ) return
        if( self%refine /= 'map_device' .and. self%refine /= 'map_rows' .and. self%refine /= 'joint_rows' ) return
        call self%pmaps%set_shiftmap_options(WORKFLOW_MATCH_MAP_TILE, .false., .false., l_on)
        self%l_map_parts = l_on
    end subroutine match_parts

    module subroutine match_part_rows( self, ts, rec )
        class(wf_match),    intent(in)    :: self
        real(real64),       intent(in)    :: ts(:)
        type(bench_record), intent(inout) :: rec
        character(len=:), allocatable :: u
        if( .not. map_path(self) ) return
        ! the device's stages are its wall seconds, the host's maps the team's thread-seconds
        u = ' (thread-s)'
        if( self%refine /= 'map' ) u = ' (s)'
        call rec%add('parts screen construction'//u, es_m(self%map_s(1)))
        call rec%add('parts screen selection'//u, es_m(self%map_s(2)))
        call rec%add('parts screen reduction'//u, es_m(self%map_s(3)))
        if( self%refine /= 'map' ) call rec%add('parts screen copy-out (s)', &
            &es_m(self%map_s(4)))
        call rec%add('parts screen, the stage in this pass (s)', es_m(ts(3)))
        call rec%add('parts refine, the stage in this pass (s)', es_m(ts(4)))
        call rec%add('parts maps a particle', es_m(real(self%nmaps, real64) / real(max(1, size(self%pids)), real64)))
    end subroutine match_part_rows

    ! a real as text in the record's form
    pure function es_m( x ) result(s)
        real(real64), intent(in) :: x
        character(len=:), allocatable :: s
        character(len=24)             :: b
        write(b, '(es14.6)') x
        s = trim(adjustl(b))
    end function es_m

    pure function itoa_m( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa_m

end submodule mlxf_bench_workflow_match
