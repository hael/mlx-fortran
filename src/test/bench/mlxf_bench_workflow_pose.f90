!@descr: the workflow benchmark's pose workflow: one state's two references prepared and a part's batches of particles refined by the bounded five-parameter transaction, as SIMPLE's Cartesian alignment, on the host route (one particle per thread to its solve's end) or with the GPU's fused pose kernel in lockstep
! The data are synthetic, as the Cartesian benchmark's: a volume of seeded blobs, a CTF, and a pool of particles made
! once (the calculator's prediction at a seeded pose times the CTF's modulus, plus seeded noise; the start displaced
! from the planted pose). A pass sets both references (set_ref), then per batch stages the slots under the team and
! runs refine_pose_batch (align). A part refines its own batches, of 50 particles per thread, taken in order from
! the pool where the previous part's end. For the agreement of the modes the particles are noise-free and made by
! the host route for both, and each route keeps its batches as they returned.
submodule (mlxf_bench_workflow) mlxf_bench_workflow_pose
use mlxf,                      only: mlx_synchronize
use mlxf_test_defs,            only: OBJFUN_EUCLID, CARTFT_FORMS, CARTFT_TILE_DEFAULT, CARTFT_PARTIALS, &
                                     CARTFT_FUSED_TG, CARTFT_FUSED_QUANTUM, CARTFT_PARTIALS_FUSED, &
                                     CARTFT_FUSED_COMPENSATED, CARTFT_BENCH_POOL, CARTFT_BENCH_NOISE, &
                                     CARTFT_BENCH_START_DEG, CARTFT_BENCH_START_PX, CARTFT_TRS, CARTFT_ROTATION_BOUND, &
                                     CARTFT_ACCEPTED, CARTFT_REC_ROT, CARTFT_REC_SHIFT, CARTFT_POSE_FLOOR_FACTOR, &
                                     CARTFT_CEIL_REC, CARTFT_SOLVE_TOL, WORKFLOW_POSE_SEED
use mlxf_toy_cartft_pose_opt,  only: right_increment_rotation
use mlxf_toy_cartft_workspace, only: cartft_kernel_source_available
use mlxf_cartft_fixture,       only: cartft_rotation_error
use mlxf_test_random,          only: set_fixed_seed, seeded_random
implicit none

! the stages of a pass: the references of both halves, then the batches' staging and solves
character(len=*), parameter :: STAGES(2)   = [character(len=8) :: 'set_ref', 'align']
! the planted shifts lie in [-PLANT_SHIFT, PLANT_SHIFT] pixels per axis
real(real64),     parameter :: PLANT_SHIFT = 3._real64
real(real64),     parameter :: PI          = acos(-1._real64)

contains

    module subroutine pose_prepare( self, cfg, msg )
        class(wf_pose),                intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
        type(cartft_calc) :: maker
        integer(int64)    :: c0, c1, rate
        integer           :: n
        msg        = ''
        n          = cfg%ws%box
        self%batch = cfg%ws%batch * cfg%nthr
        self%vol   = blob_volume(n, WORKFLOW_POSE_SEED, 0)
        allocate(self%calc)
        ! the calculator plans its transform here, outside the passes
        call system_clock(c0, rate)
        call self%calc%new(1, n, self%batch, params=parameters(nthr=cfg%nthr, l_mlx=cfg%l_gpu, &
            &l_fftw_measure=cfg%l_measure))
        call system_clock(c1)
        self%plan_s = real(c1 - c0, real64) / real(rate, real64)
        if( note(self%calc%message()) ) return
        ! the GPU's forms explicitly: the fused pose kernel with its launch where MLX builds it (the graph form
        ! otherwise), the graph's tile and partials
        self%form = CARTFT_FORMS%graph
        if( cfg%l_gpu )then
            if( cartft_kernel_source_available() ) self%form = CARTFT_FORMS%fused
            call self%calc%set_eval_form(self%form)
            if( note(self%calc%message()) ) return
            call self%calc%set_eval_tile(CARTFT_TILE_DEFAULT, CARTFT_PARTIALS)
            if( note(self%calc%message()) ) return
            call self%calc%set_eval_kernel(CARTFT_FUSED_TG, CARTFT_FUSED_QUANTUM, CARTFT_PARTIALS_FUSED, &
                &CARTFT_FUSED_COMPENSATED)
            if( note(self%calc%message()) ) return
        endif
        call self%opt%new(n, n, CARTFT_TRS, CARTFT_ROTATION_BOUND)
        if( note(self%opt%message()) ) return
        call self%calc%set_ref(1, .true., self%vol)
        if( note(self%calc%message()) ) return
        call self%calc%set_ref(1, .false., self%vol)
        if( note(self%calc%message()) ) return
        call self%calc%set_sigma2(cfg%ws%kfrom, reshape([(1._real32, n = 1, 2 * (cfg%ws%kto - cfg%ws%kfrom + 1))], &
            &[cfg%ws%kto - cfg%ws%kfrom + 1, 2]))
        if( note(self%calc%message()) ) return
        ! the particles by the route's own prediction; for the agreement by the host route's for both routes
        if( cfg%l_agree .and. cfg%l_gpu )then
            call maker%new(1, cfg%ws%box, 1, params=parameters(nthr=cfg%nthr, l_mlx=.false.))
            if( note(maker%message()) ) return
            call maker%set_ref(1, .true., self%vol)
            call maker%set_ref(1, .false., self%vol)
            if( note(maker%message()) ) return
            call make_particles(self, cfg, maker)
            call maker%kill()
        else
            call make_particles(self, cfg, self%calc)
        endif
        if( note(self%calc%message()) ) return
        if( cfg%l_agree ) allocate(self%keep(cfg%ws%nwork))

      contains

        ! keeps the first refusal in msg; true when there is one
        logical function note( m )
            character(len=*), intent(in) :: m
            if( len(msg) == 0 .and. len(m) > 0 ) msg = m
            note = len(msg) > 0
        end function note

    end subroutine pose_prepare

    ! the CTF on the pixels and the pool of particles: per particle a uniform planted rotation and shift, maker's
    ! prediction there times the CTF's modulus (the observation phase-flipped), seeded complex Gaussian noise of
    ! CARTFT_BENCH_NOISE times the band's mean model power per pixel (none for the agreement), and the start
    ! displaced by up to CARTFT_BENCH_START_DEG degrees and CARTFT_BENCH_START_PX pixels
    subroutine make_particles( self, cfg, maker )
        class(wf_pose),     intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(cartft_calc),  intent(inout) :: maker
        complex(real32), allocatable :: pred(:,:)
        real(real64)                 :: u(4), q(4), axis(3), ang, pw, sigma
        integer                      :: i, h, k, b2, n, npool
        b2    = cfg%ws%box / 2
        npool = CARTFT_BENCH_POOL
        call set_fixed_seed(WORKFLOW_POSE_SEED + 7)
        allocate(self%ctf(-b2:b2, -b2:b2))
        call seeded_random(u)
        do k = -b2, b2
            do h = -b2, b2
                self%ctf(h, k) = real(-sin(0.3_real64 + u(1) + (20._real64 + 10._real64 * u(2)) * real(h * h + k * k, &
                    &real64) / real(b2 * b2, real64)), real32)
            end do
        end do
        allocate(self%half(npool), self%obs(-b2:b2, -b2:b2, npool), self%rot0(3, 3, npool), self%shift0(2, npool))
        allocate(self%rot(3, 3, npool), self%shift(2, npool), pred(-b2:b2, -b2:b2))
        do i = 1, npool
            self%half(i) = 1 + modulo(i - 1, 2)
            call seeded_random(u)
            q = [sqrt(1._real64 - u(1)) * sin(2._real64 * PI * u(2)), sqrt(1._real64 - u(1)) * cos(2._real64 * PI * u(2)), &
                &sqrt(u(1)) * sin(2._real64 * PI * u(3)), sqrt(u(1)) * cos(2._real64 * PI * u(3))]
            self%rot0(:, :, i) = quaternion_matrix(q)
            call seeded_random(u)
            self%shift0(:, i) = PLANT_SHIFT * (2._real64 * u(1:2) - 1._real64)
            call maker%predict(1, self%half(i) == 1, self%rot0(:, :, i), self%shift0(:, i), pred)
            pw = 0._real64
            n  = 0
            do k = -b2, b2
                do h = -b2, b2
                    pred(h, k) = pred(h, k) * abs(self%ctf(h, k))
                    if( h * h + k * k < cfg%ws%kfrom**2 .or. h * h + k * k > cfg%ws%kto**2 ) cycle
                    pw = pw + abs(cmplx(pred(h, k), kind=real64))**2
                    n  = n + 1
                end do
            end do
            sigma = sqrt(CARTFT_BENCH_NOISE * pw / real(max(n, 1), real64) / 2._real64)
            ! the draws are made in both cases, so that the poses and the starts are the same
            call add_noise(pred, merge(0._real64, sigma, cfg%l_agree))
            self%obs(:, :, i) = pred
            call seeded_random(u)
            axis = 2._real64 * u(1:3) - 1._real64
            axis = axis / norm2(axis)
            ang  = CARTFT_BENCH_START_DEG * PI / 180._real64 * u(4)
            self%rot(:, :, i) = right_increment_rotation(self%rot0(:, :, i), ang * axis)
            call seeded_random(u)
            self%shift(:, i) = self%shift0(:, i) + CARTFT_BENCH_START_PX * u(1) * [cos(2._real64 * PI * u(2)), &
                               &sin(2._real64 * PI * u(2))]
        end do
    end subroutine make_particles

    ! seeded complex Gaussian noise of variance 2 sigma**2 per pixel, drawn on the half plane, the mate conjugate
    subroutine add_noise( x, sigma )
        complex(real32), intent(inout) :: x(:,:)
        real(real64),    intent(in)    :: sigma
        real(real64)    :: u(2)
        complex(real64) :: nz
        integer         :: h, k, b2, c
        b2 = (size(x, 1) - 1) / 2
        c  = b2 + 1
        do k = -b2, b2
            do h = 0, b2
                if( h == 0 .and. k < 0 ) cycle
                call seeded_random(u)
                u(1) = max(u(1), tiny(1._real64))
                nz   = sigma * sqrt(-2._real64 * log(u(1))) * cmplx(cos(2._real64 * PI * u(2)), sin(2._real64 * PI * u(2)), &
                       &real64)
                if( h == 0 .and. k == 0 ) nz = cmplx(real(nz), 0._real64, real64)
                x(c + h, c + k) = cmplx(cmplx(x(c + h, c + k), kind=real64) + nz, kind=real32)
                if( h > 0 .or. k > 0 ) x(c - h, c - k) = conjg(x(c + h, c + k))
            end do
        end do
    end subroutine add_noise

    pure function quaternion_matrix( q ) result(r)
        real(real64), intent(in) :: q(4)
        real(real64) :: r(3, 3)
        r(1, :) = [1._real64 - 2._real64 * (q(2)**2 + q(3)**2), 2._real64 * (q(1) * q(2) - q(3) * q(4)), &
                   &2._real64 * (q(1) * q(3) + q(2) * q(4))]
        r(2, :) = [2._real64 * (q(1) * q(2) + q(3) * q(4)), 1._real64 - 2._real64 * (q(1)**2 + q(3)**2), &
                   &2._real64 * (q(2) * q(3) - q(1) * q(4))]
        r(3, :) = [2._real64 * (q(1) * q(3) - q(2) * q(4)), 2._real64 * (q(2) * q(3) + q(1) * q(4)), &
                   &1._real64 - 2._real64 * (q(1)**2 + q(2)**2)]
    end function quaternion_matrix

    ! the pool's particle in slot i of the part's batch b: the parts take the pool in order, one after the other
    pure integer function pool_index( self, cfg, b, i ) result(p)
        class(wf_pose),     intent(in) :: self
        type(workflow_cfg), intent(in) :: cfg
        integer,            intent(in) :: b, i
        p = 1 + modulo(((cfg%part - 1) * cfg%ws%nwork + b - 1) * self%batch + i - 1, size(self%half))
    end function pool_index

    pure module integer function pose_nstages( self )
        class(wf_pose), intent(in) :: self
        pose_nstages = size(STAGES)
    end function pose_nstages

    module function pose_stage_name( self, k ) result(s)
        class(wf_pose), intent(in) :: self
        integer,        intent(in) :: k
        character(len=:), allocatable :: s
        s = trim(STAGES(k))
    end function pose_stage_name

    module subroutine pose_stage( self, cfg, k )
        class(wf_pose),     intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
        type(cartft_pose_batch) :: batch
        integer                 :: b, i, p
        if( len(self%msg) > 0 ) return
        if( STAGES(k) == 'set_ref' )then
            call self%calc%set_ref(1, .true., self%vol)
            if( note('set_ref', self%calc%message()) ) return
            call self%calc%set_ref(1, .false., self%vol)
            if( note('set_ref', self%calc%message()) ) return
            return
        endif
        self%ntrans    = 0
        self%naccepted = 0
        self%nevals    = 0
        do b = cfg%lo, cfg%hi
            ! the slots staged by the team, then the batch at its starts refined to every status
            !$omp parallel do default(shared) private(i, p) schedule(static) proc_bind(close)
            do i = 1, self%batch
                p = pool_index(self, cfg, b, i)
                call self%calc%set_ptcl(i, self%obs(:, :, p), self%ctf, self%half(p), [cfg%ws%kfrom, cfg%ws%kto])
            end do
            !$omp end parallel do
            call batch_of(self, cfg, b, batch)
            call self%opt%refine_pose_batch(self%calc, batch)
            if( note('refine_pose_batch', self%opt%message()) ) return
            self%ntrans    = self%ntrans + self%batch
            self%naccepted = self%naccepted + count(batch%status == CARTFT_ACCEPTED)
            self%nevals    = self%nevals + sum(batch%passes)
            if( cfg%l_agree ) self%keep(b) = batch
        end do

      contains

        ! keeps the first refusal in the workflow's message; true when there is one
        logical function note( what, m )
            character(len=*), intent(in) :: what, m
            if( len(self%msg) == 0 .and. len(m) > 0 ) self%msg = 'pose: '//what//': '//m
            note = len(self%msg) > 0
        end function note

    end subroutine pose_stage

    ! the part's batch b: slot i holds its pool particle at its start
    subroutine batch_of( self, cfg, b, batch )
        class(wf_pose),          intent(in)  :: self
        type(workflow_cfg),      intent(in)  :: cfg
        integer,                 intent(in)  :: b
        type(cartft_pose_batch), intent(out) :: batch
        integer :: i, p
        allocate(batch%iptcl(self%batch), batch%state(self%batch), batch%iseven(self%batch))
        allocate(batch%rotmat(3, 3, self%batch), batch%shift(2, self%batch))
        do i = 1, self%batch
            p = pool_index(self, cfg, b, i)
            batch%iptcl(i)        = i
            batch%state(i)        = 1
            batch%iseven(i)       = self%half(p) == 1
            batch%rotmat(:, :, i) = self%rot(:, :, p)
            batch%shift(:, i)     = self%shift(:, p)
        end do
    end subroutine batch_of

    ! the device's queue complete
    module subroutine pose_settle( self, cfg )
        class(wf_pose),     intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        if( cfg%l_gpu ) call mlx_synchronize()
    end subroutine pose_settle

    ! the particles of the part's batches
    module subroutine pose_units( self, cfg, n, unit )
        class(wf_pose),                intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
        n    = real(cfg%hi - cfg%lo + 1, real64) * real(self%batch, real64)
        unit = 'particles'
    end subroutine pose_units

    module subroutine pose_context( self, cfg, rec )
        class(wf_pose),     intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
        character(len=32) :: b
        if( cfg%l_gpu )then
            ! the route the passes took: a fused kernel MLX refuses at its evaluation leaves the graph form
            call rec%add('forms', 'MLX backend: the '//trim(merge('fused', 'graph', self%calc%eval_form() == &
                &CARTFT_FORMS%fused))// &
                &' pose evaluation ('//itoa_p(CARTFT_FUSED_TG)//' threads per group, entry quantum '// &
                &itoa_p(CARTFT_FUSED_QUANTUM)//'), the transactions of a batch in lockstep')
        else
            call rec%add('forms', 'host route: FFTW''s 3D transform and the expansion per reference, one particle '// &
                &'per iteration of the team''s loop, its solve carried to the end by its thread')
        endif
        call rec%add('batches', itoa_p(cfg%hi - cfg%lo + 1)//' per part of '//itoa_p(self%batch)//' particles ('// &
            &itoa_p(cfg%ws%batch)//' per thread), from a pool of '//itoa_p(size(self%half)))
        call rec%add('band', 'shells '//itoa_p(cfg%ws%kfrom)//' to '//itoa_p(cfg%ws%kto)//', the Euclidean objective')
        call rec%add('last pass', itoa_p(self%ntrans)//' transactions, '//itoa_p(self%naccepted)//' accepted, '// &
            &itoa_p(self%nevals)//' evaluations')
        call rec%add('reference cost', 'none in hand for this workflow')
        write(b, '(es14.6)') real(cfg%hi - cfg%lo + 1, real64) * real(self%batch, real64)
        call rec%add('units align', trim(adjustl(b))//' particles')
    end subroutine pose_context

    ! the host route's refined poses (self) and the GPU's (other) on noise-free particles from the same starts:
    ! every transaction of both commits, each route recovers the planted poses as the optimizer's tester demands of
    ! a noise-free recovery (CARTFT_POSE_FLOOR_FACTOR times the frozen numbers, under the ceiling), and the two
    ! routes' poses lie within the sum of the two bounds of each other
    module subroutine pose_agree( self, other, msg )
        class(wf_pose),                intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
        real(real64) :: erot(3), eshift(3), brot, bshift
        integer      :: b, i, p, nbad(2), n
        msg = 'the GPU route is not a pose workflow'
        select type( other )
            type is( wf_pose )
                msg = ''
                if( .not. allocated(self%keep) .or. .not. allocated(other%keep) )then
                    msg = 'a route kept no batches'
                    return
                endif
                erot   = 0._real64
                eshift = 0._real64
                nbad   = 0
                n      = 0
                do b = 1, size(self%keep)
                    if( .not. allocated(self%keep(b)%status) .or. .not. allocated(other%keep(b)%status) )then
                        msg = 'a route kept no batch '//itoa_p(b)
                        return
                    endif
                    nbad(1) = nbad(1) + count(self%keep(b)%status /= CARTFT_ACCEPTED)
                    nbad(2) = nbad(2) + count(other%keep(b)%status /= CARTFT_ACCEPTED)
                    do i = 1, size(self%keep(b)%iptcl)
                        ! the parts' offset is 0: the agreement runs one part
                        p = 1 + modulo((b - 1) * self%batch + i - 1, size(self%half))
                        n = n + 1
                        erot(1)   = max(erot(1), cartft_rotation_error(self%keep(b)%rotmat(:, :, i), self%rot0(:, :, p)))
                        erot(2)   = max(erot(2), cartft_rotation_error(other%keep(b)%rotmat(:, :, i), self%rot0(:, :, p)))
                        erot(3)   = max(erot(3), cartft_rotation_error(self%keep(b)%rotmat(:, :, i), &
                            &other%keep(b)%rotmat(:, :, i)))
                        eshift(1) = max(eshift(1), norm2(self%keep(b)%shift(:, i) - self%shift0(:, p)))
                        eshift(2) = max(eshift(2), norm2(other%keep(b)%shift(:, i) - self%shift0(:, p)))
                        eshift(3) = max(eshift(3), norm2(self%keep(b)%shift(:, i) - other%keep(b)%shift(:, i)))
                    end do
                end do
                brot   = CARTFT_POSE_FLOOR_FACTOR * CARTFT_REC_ROT
                bshift = CARTFT_POSE_FLOOR_FACTOR * CARTFT_REC_SHIFT
                write(*,'(a,i0,a,i0,a,i0)') '    transactions ', n, '; not accepted: cpu ', nbad(1), ', gpu ', nbad(2)
                write(*,'(a,es10.3,a,es10.3,a,es10.3,a)') '    planted rotations recovered within (rad): cpu ', erot(1), &
                    &', gpu ', erot(2), ' (bound ', brot, ')'
                write(*,'(a,es10.3,a,es10.3,a,es10.3,a)') '    planted shifts recovered within (pixels): cpu ', eshift(1), &
                    &', gpu ', eshift(2), ' (bound ', bshift, ')'
                write(*,'(a,es10.3,a,es10.3,a,es10.3,a,es10.3,a,es10.3,a)') '    refined poses differ by ', erot(3), &
                    &' rad and ', eshift(3), ' pixels (bounds ', 2._real64 * brot, ' and ', 2._real64 * bshift, &
                    &'; the double-precision solve''s tolerance is ', CARTFT_SOLVE_TOL, ')'
                if( nbad(1) > 0 ) msg = msg//' cpu transactions not accepted: '//itoa_p(nbad(1))
                if( nbad(2) > 0 ) msg = msg//' gpu transactions not accepted: '//itoa_p(nbad(2))
                ! a NaN counts as beyond its bound
                if( .not. (erot(1) <= brot .and. eshift(1) <= bshift .and. erot(1) <= CARTFT_CEIL_REC .and. &
                    &eshift(1) <= CARTFT_CEIL_REC) ) msg = msg//' the cpu route does not recover the planted poses'
                if( .not. (erot(2) <= brot .and. eshift(2) <= bshift .and. erot(2) <= CARTFT_CEIL_REC .and. &
                    &eshift(2) <= CARTFT_CEIL_REC) ) msg = msg//' the gpu route does not recover the planted poses'
                if( .not. (erot(3) <= 2._real64 * brot .and. eshift(3) <= 2._real64 * bshift) ) msg = msg// &
                    &' the refined poses differ beyond the bound'
                if( n == 0 ) msg = msg//' no transaction was compared'
        end select
    end subroutine pose_agree

    module subroutine pose_kill( self )
        class(wf_pose), intent(inout) :: self
        call self%opt%kill()
        if( allocated(self%calc) )then
            call self%calc%kill()
            deallocate(self%calc)
        endif
        if( allocated(self%vol) ) deallocate(self%vol)
        if( allocated(self%ctf) ) deallocate(self%ctf)
        if( allocated(self%obs) ) deallocate(self%obs, self%half, self%rot0, self%shift0, self%rot, self%shift)
        if( allocated(self%keep) ) deallocate(self%keep)
    end subroutine pose_kill

    pure function itoa_p( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa_p

end submodule mlxf_bench_workflow_pose
