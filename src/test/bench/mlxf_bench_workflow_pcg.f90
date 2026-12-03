!@descr: the workflow benchmark's pcg workflow: a state's half maps reconstructed from their raw accumulators by the toy reconstructor_pcg (set_raw_accum, end_accum, the solve at two and at five iterations), on the host route (FFTW's threaded transforms) or with the GPU
! The data are the reconstruction fixture's, as the PCG benchmark's: per parity the accumulators of 4 box seeded
! planes of full coverage, made once in double precision and rounded once. The two reconstructors (even, odd) are
! made once with production's absolute ridge and a spherical support; a pass takes each half map through
! set_raw_accum, end_accum and the two solves from zero, the parities in turn. The assembly is one step of a job:
! one process does all of it with all the threads. For the agreement of the modes each route keeps its shipped maps.
submodule (mlxf_bench_workflow) mlxf_bench_workflow_pcg
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite
use mlxf_test_defs,            only: PCG_LAMBDA, RECON_PCG_PLANES_PER_N, RECON_PCG_TOLERANCES, WORKFLOW_PCG_SEED, &
                                     WORKFLOW_PCG_MSKRAD_FRAC
use mlxf_toy_pcg_solver,       only: pcg_solver_outcome
use mlxf_oracle_recon_fixture, only: oracle_recon_fixture_accum
use mlxf_test_utils,           only: seeded_uniform, bits_equal
implicit none

! the stages of one half map, and the iterations of its two solves (production's)
character(len=*), parameter :: STAGES(4) = [character(len=16) :: 'set_raw_accum', 'end_accum', 'solve_2', 'solve_5']
integer,          parameter :: MAXITS(2) = [2, 5]

contains

    module subroutine pcg_prepare( self, cfg, msg )
        class(wf_pcg),                 intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
        complex(real64), allocatable :: b64(:,:,:)
        real(real64),    allocatable :: d64(:,:,:), u(:)
        integer(int64)               :: c0, c1, rate
        integer                      :: n, h
        msg        = ''
        n          = cfg%ws%box
        self%nwork = cfg%hi - cfg%lo + 1
        allocate(self%recs(2), self%b(n + 1, 2 * n, 2 * n, 2), self%d(n + 1, 2 * n, 2 * n, 2))
        allocate(b64(n + 1, 2 * n, 2 * n), d64(n + 1, 2 * n, 2 * n))
        do h = 1, 2
            u = seeded_uniform(3 * RECON_PCG_PLANES_PER_N * n + 3, WORKFLOW_PCG_SEED + h)
            call oracle_recon_fixture_accum(n, u, b64, d64)
            self%b(:, :, :, h) = cmplx(real(b64, real32), real(aimag(b64), real32), real32)
            self%d(:, :, :, h) = real(d64, real32)
            ! the reconstructor plans its transforms here, outside the passes
            call system_clock(c0, rate)
            call self%recs(h)%new(n, lambda=PCG_LAMBDA, params=parameters(nthr=cfg%nthr, l_mlx=cfg%l_gpu, &
                &l_fftw_measure=cfg%l_measure))
            call system_clock(c1)
            self%plan_s = self%plan_s + real(c1 - c0, real64) / real(rate, real64)
            if( len(self%recs(h)%message()) > 0 )then
                msg = 'pcg: '//self%recs(h)%message()
                return
            endif
            call self%recs(h)%set_window_sphere(WORKFLOW_PCG_MSKRAD_FRAC * real(n, real32))
        end do
        if( cfg%l_agree ) allocate(self%x(n, n, n, 2, 2), source=0._real32)
    end subroutine pcg_prepare

    pure module integer function pcg_nstages( self )
        class(wf_pcg), intent(in) :: self
        pcg_nstages = size(STAGES) * self%nwork
    end function pcg_nstages

    module function pcg_stage_name( self, k ) result(s)
        class(wf_pcg), intent(in) :: self
        integer,       intent(in) :: k
        character(len=:), allocatable :: s
        s = trim(STAGES(modulo(k - 1, size(STAGES)) + 1))
    end function pcg_stage_name

    ! stage k is step modulo(k - 1, 4) + 1 of half map (k - 1) / 4 + 1, whose parity alternates
    module subroutine pcg_stage( self, cfg, k )
        class(wf_pcg),      intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
        type(pcg_solver_outcome)  :: oc
        real(real32), allocatable :: x(:,:,:)
        integer                   :: h, s, n, j
        if( len(self%msg) > 0 ) return
        n = cfg%ws%box
        h = modulo((k - 1) / size(STAGES), 2) + 1
        s = modulo(k - 1, size(STAGES)) + 1
        select case( trim(STAGES(s)) )
            case( 'set_raw_accum' )
                call self%recs(h)%set_raw_accum(self%b(:, :, :, h), self%d(:, :, :, h))
            case( 'end_accum' )
                call self%recs(h)%end_accum(.true.)
                if( note('end_accum', self%recs(h)%message()) ) return
            case default
                j = s - 2
                allocate(x(n, n, n), source=0._real32)
                call self%recs(h)%solve_accum(x, maxits=MAXITS(j), rtol=0._real32, outcome=oc)
                if( note('solve_accum', self%recs(h)%message()) ) return
                if( oc%iteration_count /= MAXITS(j) )then
                    if( note('solve_accum', 'the solve ended as '//trim(oc%stop_reason)) ) return
                endif
                self%niters(h, j) = oc%iteration_count
                self%resid(h, j)  = oc%final_rel_residual
                if( cfg%l_agree )then
                    ! a later half map of the parity has the same accumulators: its map is the one before, bit for bit
                    if( (k - 1) / size(STAGES) >= 2 )then
                        self%nrepeat = self%nrepeat + 1
                        if( .not. all(bits_equal(x, self%x(:, :, :, h, j))) ) self%ndiffer = self%ndiffer + 1
                    endif
                    self%x(:, :, :, h, j) = x
                endif
        end select

      contains

        ! keeps the first refusal in the workflow's message; true when there is one
        logical function note( what, m )
            character(len=*), intent(in) :: what, m
            if( len(self%msg) == 0 .and. len(m) > 0 ) self%msg = 'pcg: '//what//': '//m
            note = len(self%msg) > 0
        end function note

    end subroutine pcg_stage

    ! every stage ends complete on both routes: end_accum waits for its finalisation and a solve brings its map to
    ! the host
    module subroutine pcg_settle( self, cfg )
        class(wf_pcg),      intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
    end subroutine pcg_settle

    module subroutine pcg_units( self, cfg, n, unit )
        class(wf_pcg),                 intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
        n    = real(cfg%hi - cfg%lo + 1, real64)
        unit = 'half maps'
    end subroutine pcg_units

    module subroutine pcg_context( self, cfg, rec )
        class(wf_pcg),      intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
        character(len=24) :: b
        integer           :: n
        n = cfg%ws%box
        if( cfg%l_gpu )then
            call rec%add('forms', 'MLX backend: the assembly, the operator and the engine as graphs, the engine''s '// &
                &'scalars on the host in double (two waits per iteration)')
        else
            call rec%add('forms', 'host route: FFTW''s 3D transforms of the padded grid on '//itoa_g(cfg%nthr)// &
                &' threads, the spectra''s products under the team, the engine''s inner products in double')
        endif
        call rec%add('grid', 'padded '//itoa_g(2 * n)//' cubed, half maps '//itoa_g(self%nwork)//' a pass, each '// &
            &'solved from zero at '//itoa_g(MAXITS(1))//' and at '//itoa_g(MAXITS(2))//' iterations')
        write(b, '(f0.2)') WORKFLOW_PCG_MSKRAD_FRAC * real(n, real32)
        call rec%add('support', 'a sphere of radius '//trim(b)//' pixels, soft edge')
        write(b, '(es10.3)') PCG_LAMBDA
        call rec%add('ridge', 'absolute, '//trim(adjustl(b)))
        write(b, '(es10.3)') self%resid(1, 2)
        call rec%add('last pass', 'iterations '//itoa_g(self%niters(1, 1))//' and '//itoa_g(self%niters(1, 2))// &
            &'; relative residual after '//itoa_g(MAXITS(2))//' of the even half '//trim(adjustl(b)))
        call rec%add('process', 'one, with all the threads of the setting: the assembly is one step of a job')
        call rec%add('reference cost', 'none in hand for this workflow')
    end subroutine pcg_context

    ! the shipped maps of both parities after two and after five iterations agree within the sum of the two
    ! routes' frozen bounds on an iterate, in the relative 2-norm; both routes ran the iterations asked; and on
    ! each route the maps a pass made again from the same accumulators, under the same team, are the same bits
    module subroutine pcg_agree( self, other, msg )
        class(wf_pcg),                 intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
        real(real64) :: e, bound, den
        integer      :: h, j, k
        msg = 'the GPU route is not a pcg workflow'
        select type( other )
            type is( wf_pcg )
                msg = ''
                if( .not. allocated(self%x) .or. .not. allocated(other%x) )then
                    msg = 'a route kept no maps'
                    return
                endif
                bound = 0._real64
                do k = 1, size(RECON_PCG_TOLERANCES)
                    if( trim(RECON_PCG_TOLERANCES(k)%name) == 'iterate' ) bound = 2._real64 * RECON_PCG_TOLERANCES(k)%frozen
                end do
                if( .not. (bound > 0._real64) ) msg = ' the iterate''s bound is not frozen'
                write(*,'(a,i0,a,i0,a,i0,a,i0)') '    maps made again in the pass: cpu ', self%nrepeat, ', not bit for bit ', &
                    &self%ndiffer, '; gpu ', other%nrepeat, ', not bit for bit ', other%ndiffer
                if( self%ndiffer > 0 ) msg = msg//' the cpu route''s maps do not repeat bit for bit'
                if( other%ndiffer > 0 ) msg = msg//' the gpu route''s maps do not repeat bit for bit'
                do h = 1, 2
                    do j = 1, 2
                        if( self%niters(h, j) /= MAXITS(j) .or. other%niters(h, j) /= MAXITS(j) ) msg = msg// &
                            &' a solve of parity '//itoa_g(h)//' did not run '//itoa_g(MAXITS(j))//' iterations'
                        den = norm2(real(other%x(:, :, :, h, j), real64))
                        e   = huge(1._real64)
                        if( all(ieee_is_finite(self%x(:, :, :, h, j))) .and. den > 0._real64 ) e = &
                            &norm2(real(self%x(:, :, :, h, j), real64) - real(other%x(:, :, :, h, j), real64)) / den
                        write(*,'(a,i0,a,i0,a,es10.3,a,es10.3,a)') '    parity ', h, ', ', MAXITS(j), &
                            &' iterations: the maps differ by ', e, ' in the relative 2-norm (bound ', bound, ')'
                        ! a NaN counts as beyond the bound
                        if( .not. (e <= bound) ) msg = msg//' the maps of parity '//itoa_g(h)//' after '// &
                            &itoa_g(MAXITS(j))//' iterations differ beyond the bound'
                    end do
                end do
        end select
    end subroutine pcg_agree

    module subroutine pcg_kill( self )
        class(wf_pcg), intent(inout) :: self
        integer :: h
        if( allocated(self%recs) )then
            do h = 1, size(self%recs)
                call self%recs(h)%kill()
            end do
            deallocate(self%recs)
        endif
        if( allocated(self%b) ) deallocate(self%b)
        if( allocated(self%d) ) deallocate(self%d)
        if( allocated(self%x) ) deallocate(self%x)
        self%niters = 0
        self%resid  = 0._real32
        self%nwork   = 0
        self%nrepeat = 0
        self%ndiffer = 0
    end subroutine pcg_kill

    module subroutine pcg_parts( self, l_on )
        class(wf_pcg), intent(inout) :: self
        logical,       intent(in)    :: l_on
        integer :: h
        do h = 1, size(self%recs)
            call self%recs(h)%set_profile(l_on)
        end do
    end subroutine pcg_parts

    ! end_accum's parts summed over the pass's half maps, beside the pass's end_accum (ts, this pass's stages)
    module subroutine pcg_part_rows( self, ts, rec )
        class(wf_pcg),      intent(in)    :: self
        real(real64),       intent(in)    :: ts(:)
        type(bench_record), intent(inout) :: rec
        character(len=:), allocatable :: names(:)
        real(real64),     allocatable :: s(:), tot(:)
        character(len=24)             :: b
        integer                       :: h, j
        do h = 1, size(self%recs)
            call self%recs(h)%profile_seconds(names, s)
            if( .not. allocated(tot) ) allocate(tot(size(s)), source=0._real64)
            tot = tot + s
        end do
        do j = 1, size(names)
            write(b, '(es12.5)') tot(j)
            call rec%add('parts end_accum '//trim(names(j))//' (s)', trim(adjustl(b)))
        end do
        write(b, '(es12.5)') sum(tot)
        call rec%add('parts end_accum, the parts summed (s)', trim(adjustl(b)))
        write(b, '(es12.5)') sum(ts(2::size(STAGES)))
        call rec%add('parts end_accum, the stage in this pass (s)', trim(adjustl(b)))
    end subroutine pcg_part_rows

    ! an integer as text (the submodule's own: a submodule calls no private procedure of its module)
    pure function itoa_g( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa_g

end submodule mlxf_bench_workflow_pcg
