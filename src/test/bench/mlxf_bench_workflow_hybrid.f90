!@descr: the workflow benchmark's hybrid workflow: the connected chain (mlxf_toy_hybrid_cycle) of two iterations on the common fixture, reference preparation, matching, pose, the host's insertion and the PCG, on the CPU route or with the GPU's stages (mode=hybrid); or the parts' phase
! The fixture (mlxf_oracle_hybrid_fixture) is made once, outside the passes; a pass starts from its maps and runs two
! connected iterations, the second on the first's maps, every stage taking what the one before handed over. The
! chain is one process with all the threads (phase=chain); the parts' phase (phase=parts) is a part's share of the
! particles through one iteration's first four stages, no PCG. The record names each stage's route as it ran.
submodule (mlxf_bench_workflow) mlxf_bench_workflow_hybrid
use, intrinsic :: iso_fortran_env, only: int32
use mlxf,                         only: mlx_synchronize
use mlxf_test_defs,               only: OSMPL_PAD_FAC, PROJ_FORMS, PROJ_TILE_DEFAULT, PFTC_BLOCK_NB, CARTFT_FORMS, &
                                        CARTFT_ACCEPTED, WORKFLOW_MATCH_OUTER, HYBRID_SEED, hybrid_fixture_spec, &
                                        hybrid_cycle_spec
use mlxf_toy_projector_workspace, only: gather_kernel_builds
use mlxf_toy_cartft_workspace,    only: cartft_kernel_source_available
use mlxf_oracle_hybrid_fixture,   only: hybrid_fixture_make
use mlxf_test_utils,              only: bits_equal, digest_bits
implicit none

! an iteration's stages (the chain's five; the parts' phase runs the first four once)
character(len=*), parameter :: STAGES(5) = [character(len=18) :: 'prepare_references', 'match', 'pose', 'insert', &
    &'pcg']

real(real64), parameter :: PI = acos(-1._real64)

contains

    ! the fixture of the size (the part's share in the parts' phase), the chain on the route with the GPU's forms where
    ! they build, its transforms planned (the measured plan of the padded cube made here, outside the passes); under
    ! the agreement the plain composition beside it
    module subroutine hybrid_prepare( self, cfg, msg )
        class(wf_hybrid),              intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
        type(hybrid_cycle_spec) :: spec
        type(projector)         :: probe
        integer(int64)          :: c0, c1, rate
        integer                 :: n
        msg          = ''
        n            = cfg%ws%box
        self%l_parts = cfg%l_phase_parts
        allocate(self%fx)
        call hybrid_fixture_make(hybrid_fixture_spec(box=n, nptcls=cfg%ws%nwork, nrefs=cfg%ws%nrefs, &
            &pftsz=cfg%ws%pftsz, kfromto=[cfg%ws%kfrom, cfg%ws%kto], share=[cfg%lo, cfg%hi]), self%fx)
        spec = hybrid_cycle_spec(l_gpu=cfg%l_gpu, l_measure=cfg%l_measure, nthr=cfg%nthr, pcg_iters=cfg%pcg_iters, &
            &batch=cfg%ws%batch)
        spec%refine = cfg%refine
        if( cfg%l_gpu )then
            spec%proj_form = PROJ_FORMS%graph
            spec%proj_tile = PROJ_TILE_DEFAULT
            if( gather_kernel_builds() )then
                spec%proj_form = PROJ_FORMS%fused
                spec%proj_tile = cfg%ws%nrefs
            endif
            spec%pose_form = CARTFT_FORMS%graph
            if( cartft_kernel_source_available() ) spec%pose_form = CARTFT_FORMS%fused
            spec%match_nb = max(1, max(count(self%fx%half == 1), count(self%fx%half == 2)))
            if( cfg%size == 'small' ) spec%match_nb = min(spec%match_nb, WORKFLOW_MATCH_OUTER)
        else
            spec%match_nb = PFTC_BLOCK_NB
        endif
        call system_clock(c0, rate)
        call self%hc%new(spec, self%fx)
        if( cfg%l_measure .and. .not. cfg%l_gpu )then
            call probe%new(OSMPL_PAD_FAC * [n, n, n], 1._real32, params=parameters(nthr=cfg%nthr, l_mlx=.false., &
                &l_fftw_measure=.true.))
            if( len(probe%message()) > 0 ) msg = 'hybrid: '//probe%message()
            call probe%kill()
        endif
        call system_clock(c1)
        self%plan_s = real(c1 - c0, real64) / real(rate, real64)
        if( len(self%hc%message()) > 0 ) msg = 'hybrid: '//self%hc%message()
        if( len(msg) > 0 ) return
        if( cfg%l_agree )then
            spec%l_plain = .true.
            call self%hp%new(spec, self%fx)
            if( len(self%hp%message()) > 0 ) msg = 'hybrid: the plain composition: '//self%hp%message()
        endif
    end subroutine hybrid_prepare

    pure module integer function hybrid_nstages( self )
        class(wf_hybrid), intent(in) :: self
        hybrid_nstages = 2 * size(STAGES)
        if( self%l_parts ) hybrid_nstages = size(STAGES) - 1
    end function hybrid_nstages

    module function hybrid_stage_name( self, k ) result(s)
        class(wf_hybrid), intent(in) :: self
        integer,          intent(in) :: k
        character(len=:), allocatable :: s
        s = trim(STAGES(modulo(k - 1, size(STAGES)) + 1))
    end function hybrid_stage_name

    ! stage k is stage modulo(k - 1, 5) + 1 of iteration (k - 1) / 5 + 1; the first starts the pass from the
    ! fixture's maps. The parts' phase has the first iteration's first four stages
    module subroutine hybrid_stage( self, cfg, k )
        class(wf_hybrid),   intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
        integer(int64) :: c, rate
        integer        :: s, it
        if( len(self%msg) > 0 ) return
        s  = modulo(k - 1, size(STAGES)) + 1
        it = (k - 1) / size(STAGES) + 1
        call system_clock(c, rate)
        if( k == 1 )then
            self%t0 = real(c, real64) / real(rate, real64)
            call self%hc%set_maps(self%fx%maps)
            if( cfg%l_agree ) call self%hp%set_maps(self%fx%maps)
        endif
        call run_stage(self%hc, s)
        if( cfg%l_agree ) call run_stage(self%hp, s)
        if( len(self%hc%message()) > 0 ) self%msg = 'hybrid: '//self%hc%message()
        if( cfg%l_agree .and. len(self%hp%message()) > 0 ) self%msg = 'hybrid: the plain composition: '// &
            &self%hp%message()
        if( s == size(STAGES) .or. (cfg%l_phase_parts .and. s == size(STAGES) - 1) )then
            if( cfg%l_gpu ) call mlx_synchronize()
            call system_clock(c)
            self%tit(it) = real(c, real64) / real(rate, real64) - self%t0 - sum(self%tit(1:it - 1))
        endif

      contains

        subroutine run_stage( hc, j )
            type(hybrid_cycle), intent(inout) :: hc
            integer,            intent(in)    :: j
            select case( j )
                case( 1 )
                    call hc%prep_refs()
                case( 2 )
                    call hc%match()
                case( 3 )
                    call hc%refine()
                case( 4 )
                    call hc%insert()
                case default
                    call hc%reconstruct()
            end select
        end subroutine run_stage

    end subroutine hybrid_stage

    ! the device's queue complete (the maps are on the host at the PCG's end)
    module subroutine hybrid_settle( self, cfg )
        class(wf_hybrid),   intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        if( cfg%l_gpu ) call mlx_synchronize()
    end subroutine hybrid_settle

    ! the particles of a pass's iterations (the chain's two; the parts' phase's one)
    module subroutine hybrid_units( self, cfg, n, unit )
        class(wf_hybrid),              intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
        n = real(size(self%fx%id), real64)
        if( .not. cfg%l_phase_parts ) n = 2._real64 * n
        unit = 'particle iterations'
    end subroutine hybrid_units

    module subroutine hybrid_context( self, cfg, rec )
        class(wf_hybrid),   intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
        character(len=32) :: b
        integer(int64)    :: h
        integer           :: k, nk
        nk = size(STAGES)
        if( cfg%l_phase_parts ) nk = size(STAGES) - 1
        call rec%add('phase', trim(merge('parts', 'chain', cfg%l_phase_parts)))
        if( .not. cfg%l_phase_parts ) call rec%add('pcg_iters', itoa_h(cfg%pcg_iters))
        call rec%add('insert', 'cpu (the PCG toy''s host accumulation on both modes; insert=gpu is refused: no '// &
            &'pull exists for the padded lattice)')
        do k = 1, nk
            call rec%add('route '//trim(STAGES(k)), trim(self%hc%routes(k)))
        end do
        call rec%add('fixture', 'seed '//itoa_h(HYBRID_SEED)//', particles '//itoa_h(self%fx%id(1))//' to '// &
            &itoa_h(self%fx%id(size(self%fx%id)))//' of '//itoa_h(cfg%ws%nwork)//', references a half '// &
            &itoa_h(cfg%ws%nrefs)//', half ring '//itoa_h(cfg%ws%pftsz)//', shells '//itoa_h(cfg%ws%kfrom)//' to '// &
            &itoa_h(cfg%ws%kto)//'; one image a particle, its Cartesian and polar forms')
        if( cfg%l_phase_parts )then
            call rec%add('process', 'a part of the parts'' phase: one iteration''s reference preparation, matching, '// &
                &'pose and insertion of its share; no PCG, nothing handed to another part')
        else
            call rec%add('process', 'one, with all the threads of the setting: two connected iterations, the second '// &
                &'on the first''s maps; not a distributed iteration')
        endif
        write(b, '(es12.5)') self%tit(1)
        call rec%add('iteration 1 of the last pass (s)', trim(adjustl(b)))
        if( .not. cfg%l_phase_parts )then
            write(b, '(es12.5)') self%tit(2)
            call rec%add('iteration 2 of the last pass (s)', trim(adjustl(b)))
        endif
        ! the last pass's outcomes: the starts' and the refined poses' angle to the truth, the shifts' error, the
        ! accepted transactions, and the digests of the assignments, the refined poses and the maps
        write(b, '(f8.3,a,f8.3)') median_angle(self%hc%poses%rstart, self%fx%rot), ' and ', &
            &median_angle(self%hc%poses%rot, self%fx%rot)
        call rec%add('last pass poses', 'median angle to the truth (deg): start '//trim(adjustl(b))// &
            &' refined; accepted '//itoa_h(count(self%hc%poses%status == CARTFT_ACCEPTED))//' of '// &
            &itoa_h(size(self%fx%id)))
        h = 0_int64
        call digest_bits(h, self%hc%poses%iref)
        call digest_bits(h, self%hc%poses%irot)
        write(b, '(z16.16)') h
        call rec%add('digest assignments', trim(b))
        h = 0_int64
        call digest_bits(h, transfer(real(self%hc%poses%rot, real32), 0_int32, size(self%hc%poses%rot)))
        call digest_bits(h, transfer(real(self%hc%poses%shift, real32), 0_int32, size(self%hc%poses%shift)))
        write(b, '(z16.16)') h
        call rec%add('digest poses', trim(b))
        if( .not. cfg%l_phase_parts )then
            h = 0_int64
            call digest_bits(h, transfer(self%hc%maps, 0_int32, size(self%hc%maps)))
            write(b, '(z16.16)') h
            call rec%add('digest maps', trim(b))
        endif
        call rec%add('reference cost', 'none in hand for this workflow')
    end subroutine hybrid_context

    ! each route's chain hands over its plain composition's assignments, poses and maps word for word (the
    ! same-backend reference); the routes' agreement with each other is reported, not judged (their discrete
    ! decisions may differ); both ran every stage
    module subroutine hybrid_agree( self, other, msg )
        class(wf_hybrid),              intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
        msg = 'the GPU route is not a hybrid workflow'
        select type( other )
            type is( wf_hybrid )
                msg = ''
                if( .not. same_chain(self%hc, self%hp) ) msg = msg//' the cpu route is not its plain composition'
                if( .not. same_chain(other%hc, other%hp) ) msg = msg//' the hybrid route is not its plain composition'
                write(*,'(a,i0,a,i0,a)') '    the routes assign the same reference and rotation to ', &
                    &count(self%hc%poses%iref == other%hc%poses%iref .and. self%hc%poses%irot == other%hc%poses%irot), &
                    &' of ', size(self%fx%id), ' particles'
                write(*,'(a,f8.3,a,f8.3)') '    median refined angle to the truth (deg): cpu ', &
                    &median_angle(self%hc%poses%rot, self%fx%rot), ', hybrid ', &
                    &median_angle(other%hc%poses%rot, other%fx%rot)
                write(*,'(a,es10.3)') '    the maps of the two routes differ by (relative 2-norm) ', &
                    &norm2(real(self%hc%maps, real64) - real(other%hc%maps, real64)) / &
                    &norm2(real(self%hc%maps, real64))
                if( .not. (all(self%hc%niters == self%hc%spec%pcg_iters) .and. all(other%hc%niters == &
                    &other%hc%spec%pcg_iters)) ) msg = msg//' a route''s PCG did not run its iterations'
        end select
    end subroutine hybrid_agree

    module subroutine hybrid_kill( self )
        class(wf_hybrid), intent(inout) :: self
        call self%hc%kill()
        call self%hp%kill()
        if( associated(self%fx) ) deallocate(self%fx)
        self%fx  => null()
        self%tit = 0._real64
    end subroutine hybrid_kill

    ! the parts' profile: the PCG's assembly on the reconstructors that solve (the device's on the hybrid route) and the
    ! references' preparation in the polar calculator
    module subroutine hybrid_parts( self, l_on )
        class(wf_hybrid), intent(inout) :: self
        logical,          intent(in)    :: l_on
        integer :: h
        call self%hc%pftc%set_prep_profile(l_on)
        do h = 1, 2
            if( allocated(self%hc%rsol) )then
                call self%hc%rsol(h)%set_profile(l_on)
            else
                call self%hc%racc(h)%set_profile(l_on)
            endif
        end do
    end subroutine hybrid_parts

    ! the parts summed over the pass (both halves, both iterations): end_accum's beside the pass's PCG stage (the
    ! chain's only: the parts' phase runs no PCG), the references' preparation's beside the pass's stage of it (ts,
    ! this pass's stages)
    module subroutine hybrid_part_rows( self, ts, rec )
        class(wf_hybrid),   intent(in)    :: self
        real(real64),       intent(in)    :: ts(:)
        type(bench_record), intent(inout) :: rec
        character(len=:), allocatable :: names(:)
        real(real64),     allocatable :: s(:), tot(:)
        character(len=24)             :: b
        integer                       :: h, j
        do h = 1, 2
            if( self%l_parts ) exit
            if( allocated(self%hc%rsol) )then
                call self%hc%rsol(h)%profile_seconds(names, s)
            else
                call self%hc%racc(h)%profile_seconds(names, s)
            endif
            if( .not. allocated(tot) ) allocate(tot(size(s)), source=0._real64)
            tot = tot + s
        end do
        if( .not. self%l_parts )then
            do j = 1, size(names)
                write(b, '(es12.5)') tot(j)
                call rec%add('parts end_accum '//trim(names(j))//' (s)', trim(adjustl(b)))
            end do
            write(b, '(es12.5)') sum(tot)
            call rec%add('parts end_accum, the parts summed (s)', trim(adjustl(b)))
            write(b, '(es12.5)') sum(ts(size(STAGES)::size(STAGES)))
            call rec%add('parts pcg, the stage in this pass (s)', trim(adjustl(b)))
        endif
        call self%hc%pftc%prep_profile_seconds(names, s)
        do j = 1, size(names)
            write(b, '(es12.5)') s(j)
            call rec%add('parts references '//trim(names(j))//' (s)', trim(adjustl(b)))
        end do
        write(b, '(es12.5)') sum(s)
        call rec%add('parts references, the parts summed (s)', trim(adjustl(b)))
        write(b, '(es12.5)') sum(ts(1::size(STAGES)))
        call rec%add('parts prepare_references_total (s)', trim(adjustl(b)))
    end subroutine hybrid_part_rows

    ! the chain's and the plain composition's assignments, poses and maps are the same bits
    logical function same_chain( a, b )
        type(hybrid_cycle), intent(in) :: a, b
        same_chain = all(a%poses%iref == b%poses%iref) .and. all(a%poses%irot == b%poses%irot)
        if( same_chain ) same_chain = all(bits_equal(a%poses%rot, b%poses%rot)) .and. &
            &all(bits_equal(a%poses%shift, b%poses%shift))
        if( same_chain ) same_chain = all(bits_equal(a%maps, b%maps))
    end function same_chain

    ! the median angle (degrees) between each rotation and its truth
    function median_angle( r, rt ) result(m)
        real(real64), intent(in) :: r(:,:,:), rt(:,:,:)
        real(real64)              :: m, y
        real(real64), allocatable :: a(:)
        integer                   :: i, j
        allocate(a(size(r, 3)))
        do i = 1, size(r, 3)
            a(i) = 2._real64 * asin(min(1._real64, norm2(r(:, :, i) - rt(:, :, i)) / (2._real64 * sqrt(2._real64)))) * &
                &180._real64 / PI
        end do
        do i = 2, size(a)
            y = a(i)
            j = i - 1
            do
                if( j < 1 ) exit
                if( a(j) <= y ) exit
                a(j + 1) = a(j)
                j = j - 1
            end do
            a(j + 1) = y
        end do
        m = a(max(1, (size(a) + 1) / 2))
    end function median_angle

    ! an integer as text (the submodule's own: a submodule calls no private procedure of its module)
    pure function itoa_h( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa_h

end submodule mlxf_bench_workflow_hybrid
