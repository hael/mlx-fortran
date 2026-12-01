!@descr: the workflow benchmark's polar solve workflows (shift, joint, view): a part's particles refined by SIMPLE's continuous searches, on the host route (one solve a thread to its end) or on the device in lockstep rounds
! The data are the polar continuous solve's fixtures (box 64 at size=small, the middle fixture's geometry; box 160 at
! size=bench), made once with their calculators and memoized; a pass takes the part's share of the size's particles,
! recycled from the fixture's pool, in calls of the batch entry. A particle gives ten shift solves at the grid
! rotations about its planted one (shift), its joint solve (joint) or three view solves on three drawn references
! (view), each from a start displaced from the planted pose. For the agreement of the modes each route keeps the
! results of its pass.
submodule (mlxf_bench_workflow) mlxf_bench_workflow_solve
!$ use omp_lib,              only: omp_set_num_threads
use mlxf,                    only: mlx_synchronize
use mlxf_test_defs,          only: POLAR_CONT_SOLVES, POLAR_CONT_TRS, POLAR_CONT_TILT_BOUND, POLAR_CONT_MAXITS, &
                                   POLAR_CONT_TILE_GRAPH, POLAR_CONT_TILE_FUSED, POLAR_CONT_REC_CEIL, &
                                   WORKFLOW_SOLVE_CANDIDATES, WORKFLOW_SOLVE_TOPK, WORKFLOW_SOLVE_SEED
use mlxf_oracle_polar_cont,  only: oracle_polar_cont
use mlxf_polar_cont_fixture, only: polar_cont_small_fixture, polar_cont_middle_fixture, polar_cont_bench_fixture, &
                                   polar_cont_host_calcs, polar_cont_device_calcs
use mlxf_test_reduce,        only: nan_max, nan_maxval
implicit none

! the single stage of a pass: the solves of the part's particles
character(len=*), parameter :: STAGES(1)    = [character(len=8) :: 'solve']
! a start is the planted shift displaced by this length in a direction that turns with the solve
real(real64),     parameter :: START_RADIUS = 0.6_real64

contains

    module subroutine solve_prepare( self, cfg, msg )
        class(wf_solve),               intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
        type(oracle_polar_cont) :: prob
        real(real32)            :: lims(5, 2)
        msg = ''
        select case( cfg%name )
            case( 'shift' )
                self%solve = POLAR_CONT_SOLVES%shift
                self%per   = WORKFLOW_SOLVE_CANDIDATES
            case( 'joint' )
                self%solve = POLAR_CONT_SOLVES%joint
                self%per   = 1
            case default
                self%solve = POLAR_CONT_SOLVES%view
                self%per   = WORKFLOW_SOLVE_TOPK
        end select
        self%batch = cfg%ws%batch
        self%fused = cfg%l_gpu .and. cfg%l_form .and. cfg%form == 'fused'
        !$ call omp_set_num_threads(cfg%nthr)
        if( cfg%size == 'small' )then
            self%fx = polar_cont_middle_fixture(prob, self%solve, WORKFLOW_SOLVE_SEED)
        else
            self%fx = polar_cont_bench_fixture(prob, self%solve, WORKFLOW_SOLVE_SEED)
        endif
        call prob%kill()
        allocate(self%pftc, self%cftc, self%cont)
        if( cfg%l_gpu )then
            call polar_cont_device_calcs(self%fx, self%pftc, self%cftc, self%cont)
        else
            call polar_cont_host_calcs(self%fx, cfg%nthr, self%pftc, self%cftc, self%cont)
        endif
        msg = self%pftc%message()//self%cftc%message()//self%cont%message()
        if( len(msg) > 0 ) return
        ! what the solves need of the fixture is its poses and drawn references; the volume and the rings are in the
        ! calculators now
        deallocate(self%fx%vol, self%fx%rings, self%fx%ptcls, self%fx%ctf)
        lims(1:2, 1) = -real(POLAR_CONT_TRS, real32)
        lims(1:2, 2) =  real(POLAR_CONT_TRS, real32)
        lims(3, :)   = [1._real32, real(2 * self%fx%pftsz, real32)]
        lims(4:5, 1) = -real(POLAR_CONT_TILT_BOUND, real32)
        lims(4:5, 2) =  real(POLAR_CONT_TILT_BOUND, real32)
        select case( self%solve )
            case( POLAR_CONT_SOLVES%shift )
                call self%obj%new_fixed(self%pftc, lims(1:2, :), maxits=POLAR_CONT_MAXITS)
            case( POLAR_CONT_SOLVES%joint )
                call self%obj%new_joint(self%pftc, lims(1:3, :), POLAR_CONT_MAXITS)
            case default
                call self%obj%new_joint_view(self%pftc, self%cont, lims, POLAR_CONT_MAXITS)
        end select
        msg = self%obj%message()
        if( len(msg) > 0 ) return
        if( self%fused ) call self%obj%set_eval_form(.true.)
        if( cfg%l_agree ) allocate(self%keep%iptcl(0))
    end subroutine solve_prepare

    pure module integer function solve_nstages( self )
        class(wf_solve), intent(in) :: self
        solve_nstages = size(STAGES)
    end function solve_nstages

    module function solve_stage_name( self, k ) result(s)
        class(wf_solve), intent(in) :: self
        integer,         intent(in) :: k
        character(len=:), allocatable :: s
        s = trim(STAGES(k))
    end function solve_stage_name

    module subroutine solve_stage( self, cfg, k )
        class(wf_solve),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
        type(polar_cont_solve_batch) :: b
        integer                      :: w0, w1, nw
        if( len(self%msg) > 0 ) return
        self%nsolves   = 0
        self%nimproved = 0
        self%nevals    = 0
        if( cfg%l_agree ) call keep_reset(self, (cfg%hi - cfg%lo + 1) * self%per)
        w0 = cfg%lo
        do while( w0 <= cfg%hi )
            w1 = min(cfg%hi, w0 + self%batch - 1)
            nw = w1 - w0 + 1
            call make_batch(self, w0, nw, b)
            if( self%solve == POLAR_CONT_SOLVES%shift )then
                call self%obj%minimize_batch(b, cfg%nthr)
            else
                call self%obj%minimize_joint_batch(b, cfg%nthr)
            endif
            if( len(self%obj%message()) > 0 )then
                self%msg = 'solve: '//self%obj%message()
                return
            endif
            call tally(self, b, w0 - cfg%lo, cfg%l_agree)
            w0 = w1 + 1
        end do
    end subroutine solve_stage

    ! the calls' solves of the particles w0 .. w0 + nw - 1: for each the starts about its planted pose
    subroutine make_batch( self, w0, nw, b )
        class(wf_solve),              intent(in)  :: self
        integer,                      intent(in)  :: w0, nw
        type(polar_cont_solve_batch), intent(out) :: b
        real(real64) :: phi
        integer      :: e, w, k, p, n, ir, nrots
        n     = nw * self%per
        nrots = 2 * self%fx%pftsz
        allocate(b%iptcl(n), b%iref(n), b%irot(n), b%xy(2, n), b%rref(3, 3, n))
        e = 0
        do w = w0, w0 + nw - 1
            p = 1 + modulo(w - 1, self%fx%nptcls)
            do k = 1, self%per
                e   = e + 1
                phi = 2._real64 * acos(-1._real64) * real(w + k, real64) / 7._real64
                ir  = 1 + modulo(nint(self%fx%planted(3, p)) - 1, nrots)
                ir  = merge(1 + modulo(ir - 1 + k - self%per / 2 - 1, nrots), ir, self%solve == POLAR_CONT_SOLVES%shift)
                b%iptcl(e) = p
                b%iref(e)  = self%fx%iref(p)
                if( self%solve == POLAR_CONT_SOLVES%view ) b%iref(e) = 1 + modulo(self%fx%iref(p) - 1 + k - 1, self%fx%nrefs)
                b%irot(e)  = ir
                b%xy(:, e) = real(self%fx%planted(1:2, p) + START_RADIUS * [cos(phi), sin(phi)], real32)
                b%rref(:, :, e) = self%fx%rref(:, :, b%iref(e))
            end do
        end do
    end subroutine make_batch

    ! the calls' counts added; under the agreement the results copied from entry 1 of b to the kept ones at offset
    subroutine tally( self, b, off, l_keep )
        class(wf_solve),              intent(inout) :: self
        type(polar_cont_solve_batch), intent(in)    :: b
        integer,                      intent(in)    :: off
        logical,                      intent(in)    :: l_keep
        integer :: n, o
        n = size(b%iptcl)
        self%nsolves = self%nsolves + n
        self%nevals  = self%nevals + sum(b%nevals)
        if( self%solve == POLAR_CONT_SOLVES%shift )then
            self%nimproved = self%nimproved + count(b%irot_out > 0)
        else
            self%nimproved = self%nimproved + count(b%improved)
        endif
        if( .not. l_keep ) return
        o = off * self%per
        self%keep%irot_out(o+1:o+n)     = b%irot_out
        self%keep%cxy(:, o+1:o+n)       = b%cxy
        self%keep%rotind_frac(o+1:o+n)  = b%rotind_frac
        self%keep%valid(o+1:o+n)        = b%valid
        self%keep%improved(o+1:o+n)     = b%improved
        self%keep%xsol(:, o+1:o+n)      = b%xsol
        self%keep%nevals(o+1:o+n)       = b%nevals
    end subroutine tally

    ! the kept results sized for n solves
    subroutine keep_reset( self, n )
        class(wf_solve), intent(inout) :: self
        integer,         intent(in)    :: n
        if( allocated(self%keep%irot_out) ) deallocate(self%keep%irot_out, self%keep%cxy, self%keep%rotind_frac, &
            &self%keep%valid, self%keep%improved, self%keep%xsol, self%keep%nevals)
        allocate(self%keep%irot_out(n), self%keep%cxy(3, n), self%keep%rotind_frac(n), self%keep%valid(n), &
            &self%keep%improved(n), self%keep%xsol(5, n), self%keep%nevals(n))
        self%keep%irot_out    = 0
        self%keep%cxy         = 0._real32
        self%keep%rotind_frac = 0._real64
        self%keep%valid       = .false.
        self%keep%improved    = .false.
        self%keep%xsol        = 0._real64
        self%keep%nevals      = 0
    end subroutine keep_reset

    module subroutine solve_settle( self, cfg )
        class(wf_solve),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        if( cfg%l_gpu ) call mlx_synchronize()
    end subroutine solve_settle

    ! the solves of the part's particles
    module subroutine solve_units( self, cfg, n, unit )
        class(wf_solve),               intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
        n    = real(cfg%hi - cfg%lo + 1, real64) * real(self%per, real64)
        unit = 'solves'
    end subroutine solve_units

    module subroutine solve_context( self, cfg, rec )
        class(wf_solve),    intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
        character(len=32) :: b
        integer           :: tile
        tile = POLAR_CONT_TILE_GRAPH(self%solve)
        if( self%fused ) tile = POLAR_CONT_TILE_FUSED(self%solve)
        if( cfg%l_form ) call rec%add('form', cfg%form)
        if( cfg%l_gpu )then
            call rec%add('forms', 'MLX backend: the '//trim(merge('fused', 'graph', self%fused))//' form of the '// &
                &'solve''s stage, rounds in tiles of '//itoa_s(tile)//' entries, the solves of a call in lockstep')
        else
            call rec%add('forms', 'host route: FFTW''s transforms in single precision, one solve a thread of the '// &
                &'team carried to its end')
        endif
        call rec%add('calls', itoa_s(cfg%hi - cfg%lo + 1)//' particles of the part in calls of '//itoa_s(self%batch)// &
            &', '//itoa_s(self%per)//' solves each, from a pool of '//itoa_s(self%fx%nptcls)//' particles')
        call rec%add('band', 'shells '//itoa_s(cfg%ws%kfrom)//' to '//itoa_s(cfg%ws%kto)//', the Euclidean objective, lm')
        call rec%add('last pass', itoa_s(self%nsolves)//' solves, '//itoa_s(self%nimproved)//' improved, '// &
            &itoa_s(self%nevals)//' evaluations')
        call rec%add('reference cost', 'none in hand for this workflow')
        write(b, '(es14.6)') real(cfg%hi - cfg%lo + 1, real64) * real(self%per, real64)
        call rec%add('units solve', trim(adjustl(b))//' solves')
    end subroutine solve_context

    ! the host route's results (self) and the device's (other) from the same starts: every solve that both routes
    ! improved lies within the sum of their recovery bounds (shift, rotation, tilts) of the other's, and the solves
    ! one route improved and the other did not are counted
    module subroutine solve_agree( self, other, msg )
        class(wf_solve),               intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
        real(real64) :: d(3), bound(3), dfree(3)
        integer      :: e, n, nboth, nsplit, nbad
        logical      :: l_planted
        msg = 'the GPU route is not a polar solve workflow'
        select type( other )
            type is( wf_solve )
                msg = ''
                if( .not. allocated(self%keep%improved) .or. .not. allocated(other%keep%improved) )then
                    msg = 'a route kept no results'
                    return
                endif
                bound = 2._real64 * POLAR_CONT_REC_CEIL
                d     = 0._real64
                dfree = 0._real64
                n     = size(self%keep%improved)
                nboth = 0
                nsplit = 0
                nbad  = 0
                do e = 1, n
                    if( self%solve == POLAR_CONT_SOLVES%shift )then
                        if( (self%keep%irot_out(e) > 0) .neqv. (other%keep%irot_out(e) > 0) ) nsplit = nsplit + 1
                        if( self%keep%irot_out(e) == 0 .or. other%keep%irot_out(e) == 0 ) cycle
                        ! the candidate at the planted rotation (the middle of the ten) recovers a planted shift; the others
                        ! are shifts at rotations that do not match the particle, poorly determined: reported, not judged
                        if( mod(e - 1, self%per) == self%per / 2 )then
                            nboth = nboth + 1
                            d(1) = nan_max(d(1), nan_maxval(abs(real(self%keep%cxy(2:3, e) - other%keep%cxy(2:3, e), real64))))
                        else
                            dfree(1) = nan_max(dfree(1), nan_maxval(abs(real(self%keep%cxy(2:3, e) - other%keep%cxy(2:3, e), &
                                &real64))))
                        endif
                    else
                        if( self%keep%improved(e) .neqv. other%keep%improved(e) ) nsplit = nsplit + 1
                        if( .not. (self%keep%improved(e) .and. other%keep%improved(e)) ) cycle
                        ! the view solves on the particle's own reference (the first of its topk) recover a planted pose; the
                        ! others run on references that do not match it, in a flat valley where the routes' roundings
                        ! decide the end: reported, not judged
                        l_planted = self%solve /= POLAR_CONT_SOLVES%view .or. mod(e - 1, self%per) == 0
                        if( l_planted )then
                            nboth = nboth + 1
                            d(1) = nan_max(d(1), nan_maxval(abs(real(self%keep%cxy(2:3, e) - other%keep%cxy(2:3, e), real64))))
                            d(2) = nan_max(d(2), abs(self%keep%rotind_frac(e) - other%keep%rotind_frac(e)))
                            if( self%solve == POLAR_CONT_SOLVES%view ) d(3) = nan_max(d(3), nan_maxval(abs(self%keep%xsol(4:5, e) - &
                                &other%keep%xsol(4:5, e))))
                        else
                            dfree(1) = nan_max(dfree(1), nan_maxval(abs(real(self%keep%cxy(2:3, e) - other%keep%cxy(2:3, e), real64))))
                            dfree(2) = nan_max(dfree(2), abs(self%keep%rotind_frac(e) - other%keep%rotind_frac(e)))
                            dfree(3) = nan_max(dfree(3), nan_maxval(abs(self%keep%xsol(4:5, e) - other%keep%xsol(4:5, e))))
                        endif
                    endif
                end do
                if( nboth == 0 ) nbad = nbad + 1
                write(*,'(a,i0,a,i0,a,i0)') '    solves ', n, '; improved by both ', nboth, ', by one route only ', nsplit
                write(*,'(a,3es10.3,a,3es10.3,a)') '    solutions differ by (px, cells, rad): ', d, ' (bounds ', bound, ')'
                if( self%solve /= POLAR_CONT_SOLVES%joint ) write(*,'(a,3es10.3)') '    the solves not at the planted rotation or reference differ by (not judged): ', dfree
                if( .not. all(d <= bound) ) msg = msg//' the solutions differ beyond the sum of the recovery bounds'
                if( nbad > 0 ) msg = msg//' no solve was improved by both routes'
                if( nsplit * 100 > n ) msg = msg//' more than one in a hundred solves was improved by one route only'
        end select
    end subroutine solve_agree

    module subroutine solve_kill( self )
        class(wf_solve), intent(inout) :: self
        call self%obj%kill()
        if( allocated(self%cont) )then
            call self%cont%kill()
            deallocate(self%cont)
        endif
        if( allocated(self%pftc) )then
            call self%pftc%kill()
            deallocate(self%pftc)
        endif
        if( allocated(self%cftc) )then
            call self%cftc%kill()
            deallocate(self%cftc)
        endif
    end subroutine solve_kill

    pure function itoa_s( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa_s

end submodule mlxf_bench_workflow_solve
