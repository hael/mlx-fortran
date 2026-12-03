!@descr: the off-state program of the toys: what a build without MLX runs, built without USE_MLX and without the library
! It imports the toys' host modules only. It fills the polar host route's table on the fixture of sub-suite
! polarft_host and writes its lines (scripts/check_toy_offstate.sh compares them with mlxf_test_exec's), checks that
! a team of four fills the same bytes, writes the neighbourhood tables (the cone and the state fill) of the
! same fixture on the host route, asks each toy class for the MLX backend: every one must refuse with "built
! without MLX", the neighbourhood driver reporting its calculator's refusal, and asks the host backend's
! calculator for a shift map, which it refuses. The Cartesian calculator refuses both backends, its optimizer reports
! the refusal, and the resumable solve of the optimizer runs on a five-parameter quadratic evaluated here. The
! gridding reconstructor refuses the MLX backend and writes the table of its host route (calc_3Drec on the host
! fixture), which a team of four fills with the same bytes. The classic strategies run on the host route for both
! objectives and every reduction, write their lines, find a team's bytes, and the MLX backend's batch reports its
! calculator's refusal. The host transform's stub refuses a plan, the polar calculator FFTW's transform (l_fft), and
! the projector its host backend, for want of FFTW alone. The polar continuous solve's sections and searches report
! their calculators' refusals and evaluate nothing. The connected chain's driver reports its calculators' refusals: of
! the MLX backend, and on the host route for want of FFTW; its stages then do nothing.
! Exit status 1 when a check fails.
program mlxf_offstate_exec
use, intrinsic :: iso_fortran_env,   only: int32, real32, real64
use, intrinsic :: ieee_arithmetic,   only: ieee_is_nan
use mlxf_test_defs,                  only: polar_cont_round, POLAR_CONT_SOLVES, PH_PFTSZ, PH_CONES, NEIGH_ORDERS, &
                                           LM_ACCEPTED, LM_REQUEST_NONE, OBJFUN_CC, OBJFUN_EUCLID, STRATEGY3D_REDUCE, &
                                           parameters, polarft_host_fixture, polarft_host_table, polarft_neigh_table, &
                                           lm_options, cartft_pose_batch, RH_BOX, RH_NPTCLS, builder, rec_partial, &
                                           strategy3D_fixture, strategy3D_table, FFTW_MISSING, fftw_rows_spec, &
                                           hybrid_fixture, hybrid_fixture_spec, hybrid_cycle_spec
use mlxf_test_fftw,                  only: fftw_plan, fftw_available
use mlxf_toy_polarft_calc,           only: polarft_calc
use mlxf_toy_projector,              only: projector
use mlxf_toy_reconstructor_pcg,      only: reconstructor_pcg
use mlxf_toy_cartft_calc,            only: cartft_calc
use mlxf_toy_cartft_pose_opt,        only: cartft_pose_opt
use mlxf_toy_lm_solver,              only: lm_state, lm_begin, lm_advance, lm_answer
use mlxf_toy_cartft_lm_quadratic,    only: cartft_lm_quadratic
use mlxf_toy_polarft_cont_calc,      only: polarft_cont_calc
use mlxf_toy_pftc_shsrch_grad,       only: pftc_shsrch_grad
use mlxf_toy_reconstructor,          only: reconstructor
use mlxf_toy_matcher_3drec,          only: calc_3Drec
use mlxf_toy_hybrid_cycle,           only: hybrid_cycle
use mlxf_reconstructor_host_fixture, only: make_reconstructor_host_builder, write_reconstructor_host_table
use mlxf_polarft_host_fixture,       only: make_polarft_host_fixture, fill_polarft_host_table, &
                                           write_polarft_host_table, fill_polarft_neigh_table, &
                                           write_polarft_neigh_table, make_strategy3D_fixture, fill_strategy3D_table, &
                                           write_strategy3D_table
implicit none
integer,              parameter   :: SEEDS(3) = [1, 2, 3]
integer,              parameter   :: NTEAM = 4
! the reductions of the classic strategies whose lines are written, in their order
integer,              parameter   :: REDS(3) = [STRATEGY3D_REDUCE%greedy, STRATEGY3D_REDUCE%peaks, STRATEGY3D_REDUCE%shc]
! the quadratic of the resumable solve: its minimum and its diagonally dominant matrix's diagonal and coupling
real(real64),         parameter   :: QMIN(5) = [0.3_real64, -0.2_real64, 0.1_real64, 1.5_real64, -0.7_real64]
real(real64),         parameter   :: QDIAG(5) = [4._real64, 3._real64, 5._real64, 2._real64, 1._real64]
real(real64),         parameter   :: QOFF = 0.3_real64
real(real64),         parameter   :: QTOL = 1.e-8_real64
type(polarft_host_fixture)        :: fx
type(polarft_host_table)          :: one, team
type(polarft_neigh_table)         :: nt
type(polarft_calc)                :: pftc
type(projector)                   :: vol
type(reconstructor_pcg)           :: rec
real(real32)                      :: u(4, 4, 4)
real(real32),         allocatable :: hu(:,:,:)
type(cartft_calc)                 :: cftc
type(cartft_pose_opt)             :: popt
type(cartft_pose_batch)           :: pb
type(cartft_lm_quadratic)         :: quad
type(polarft_cont_calc)           :: pcont
type(pftc_shsrch_grad)            :: psrch
type(polar_cont_round)            :: rnd
real(real32)                      :: pcxy(3), plims(3, 2)
real(real64)                      :: prot
integer                           :: pirot
logical                           :: pvalid
type(lm_state)                    :: lst
type(lm_options)                  :: lopt
real(real64)                      :: qa(5, 5), qf, qg(5)
integer                           :: is, nfailed, req, i
type(reconstructor)               :: grec
type(builder)                     :: gbuild
type(rec_partial)                 :: gone, gteam
type(strategy3D_fixture)          :: sfx
type(strategy3D_table)            :: sone, steam
integer                           :: io, ired
type(hybrid_fixture), target      :: hfx
type(hybrid_cycle)                :: hc
nfailed = 0
write(*,'(a)') 'mlxf_offstate_exec: built without USE_MLX and without the library'
! the polar host route: the table of one thread, written, and that of a team
do is = 1, size(SEEDS)
    fx       = make_polarft_host_fixture(SEEDS(is))
    one%nthr = 1
    call fill_polarft_host_table(fx, one)
    call check(len(one%msg) == 0, 'the host route fills the table: '//one%msg)
    if( len(one%msg) > 0 ) cycle
    call write_polarft_host_table(fx, one)
    team%nthr = NTEAM
    call fill_polarft_host_table(fx, team)
    call check(len(team%msg) == 0, 'a team of four fills the table: '//team%msg)
    if( len(team%msg) > 0 ) cycle
    call check(all(team%order == one%order) .and. all(team%irots == one%irots) .and. &
        &all(transfer(team%dists, [0_int32]) == transfer(one%dists, [0_int32])), &
        &'a team of four fills the table of one thread, byte for byte')
    ! the neighbourhood tables of the host route: the cone of 30 degrees and the state fill, SIMPLE's block order
    nt       = polarft_neigh_table()
    nt%mode  = 'geom'
    nt%cone  = PH_CONES(1)
    nt%order = NEIGH_ORDERS%simple
    call fill_polarft_neigh_table(fx, nt)
    call check(len(nt%msg) == 0, 'the host route fills the cone table: '//nt%msg)
    if( len(nt%msg) == 0 ) call write_polarft_neigh_table(fx, nt)
    nt       = polarft_neigh_table()
    nt%mode  = 'state'
    nt%order = NEIGH_ORDERS%simple
    call fill_polarft_neigh_table(fx, nt)
    call check(len(nt%msg) == 0, 'the host route fills the state table: '//nt%msg)
    if( len(nt%msg) == 0 ) call write_polarft_neigh_table(fx, nt)
end do
! the classic strategies on the host route: one thread's lines, and a team's bytes
do is = 1, size(SEEDS)
    sfx = make_strategy3D_fixture(SEEDS(is))
    do io = 1, 2
        do ired = 1, size(REDS)
            sone  = strategy3D_table(nthr=1, cc_objfun=merge(OBJFUN_CC, OBJFUN_EUCLID, io == 1), reduce=REDS(ired))
            steam = strategy3D_table(nthr=NTEAM, cc_objfun=sone%cc_objfun, reduce=REDS(ired))
            call fill_strategy3D_table(sfx, sone)
            call fill_strategy3D_table(sfx, steam)
            call check(len(sone%msg) == 0 .and. len(steam%msg) == 0, 'the classic strategies run on the host route: '// &
                &sone%msg//steam%msg)
            if( len(sone%msg) > 0 .or. len(steam%msg) > 0 ) cycle
            call write_strategy3D_table(sfx, sone)
            call check(all(sone%os%ref == steam%os%ref) .and. all(sone%os%inpl == steam%os%inpl) .and. &
                &all(sone%os%nevals == steam%os%nevals) .and. all(transfer(sone%os%corr, [0_int32]) == &
                &transfer(steam%os%corr, [0_int32])), 'a team of four finds the orientations of one thread, byte for byte')
        end do
    end do
end do
sone = strategy3D_table(l_mlx=.true.)
call fill_strategy3D_table(sfx, sone)
call check(index(sone%msg, 'built without MLX') > 0, 'strategy3D_batch on the MLX backend reports the calculator''s '// &
    &'refusal: '//sone%msg)
! a neighbourhood fill on the MLX backend reports its calculator's refusal
nt       = polarft_neigh_table()
nt%l_mlx = .true.
call fill_polarft_neigh_table(fx, nt)
call check(index(nt%msg, 'built without MLX') > 0, 'eul_prob_tab_neigh reports the calculator''s refusal of the '// &
    &'MLX backend: '//nt%msg)
! the MLX backend is refused by every class, with the stub's message
call pftc%new(parameters(pftsz=PH_PFTSZ, l_mlx=.true.), 2, [1, 2], [1, 2])
call check(index(pftc%message(), 'built without MLX') > 0, 'polarft_calc refuses the MLX backend: '//pftc%message())
call pftc%kill()
! the host backend has no shift maps: a calculator on it refuses them
call pftc%new(parameters(pftsz=PH_PFTSZ, l_mlx=.false.), 2, [1, 2], [1, 2])
call pftc%new_shiftmap(1, [0._real64, 1._real64], 8, 2)
call check(index(pftc%message(), 'shift maps run on the MLX backend only') > 0, &
    &'polarft_calc on the host backend refuses a shift map: '//pftc%message())
call pftc%kill()
call vol%new([4, 4, 4], 1._real32)
call check(index(vol%message(), 'built without MLX') > 0, 'projector refuses the MLX backend: '//vol%message())
call vol%new([4, 4, 4], 1._real32, params=parameters(l_mlx=.false.))
call check(index(vol%message(), 'projector%new: refused: '//FFTW_MISSING) > 0, 'projector on the host backend is '// &
    &'refused only for want of FFTW: '//vol%message())
call vol%kill()
call rec%new(4)
call check(index(rec%message(), 'built without MLX') > 0, 'reconstructor_pcg refuses the MLX backend: '//rec%message())
call rec%new(4, params=parameters(l_mlx=.false.))
call check(index(rec%message(), 'reconstructor_pcg%new: refused: '//FFTW_MISSING) > 0, 'reconstructor_pcg on the host '// &
    &'backend is refused only for want of FFTW: '//rec%message())
u  = 1._real32
hu = rec%apply_normal_kernel(u(1:0, 1:0, 1:0))
call check(size(hu) == 0 .and. index(rec%message(), 'apply_normal_kernel: refused') > 0, &
    &'reconstructor_pcg applies no operator without a reconstructor: '//rec%message())
call rec%begin_accum()
call check(index(rec%message(), 'begin_accum: refused: no reconstructor') > 0, &
    &'reconstructor_pcg opens no accumulators without a reconstructor: '//rec%message())
call rec%kill()
! the Cartesian calculator refuses the MLX backend, and the host backend only for want of FFTW; its optimizer
! evaluates nothing on a refused calculator
call cftc%new(1, 16, 2)
call check(index(cftc%message(), 'built without MLX') > 0, 'cartft_calc refuses the MLX backend: '//cftc%message())
call cftc%new(1, 16, 2, params=parameters(l_mlx=.false.))
call check(index(cftc%message(), 'cartft_calc%new: refused: '//FFTW_MISSING) > 0, 'cartft_calc on the host backend '// &
    &'is refused only for want of FFTW: '//cftc%message())
call popt%new(16, 16, 5._real32, 10._real32)
call check(len(popt%message()) == 0, 'cartft_pose_opt is made without MLX: '//popt%message())
pb%iptcl  = [1]
pb%state  = [1]
pb%iseven = [.true.]
pb%rotmat = reshape([1._real64, 0._real64, 0._real64, 0._real64, 1._real64, 0._real64, 0._real64, 0._real64, &
            &1._real64], [3, 3, 1])
pb%shift  = reshape([0._real64, 0._real64], [2, 1])
call popt%refine_pose_batch(cftc, pb)
call check(pb%passes(1) == 0, 'cartft_pose_opt evaluates nothing on a refused calculator')
call popt%kill()
call cftc%kill()
! the polar continuous solve: its sections refuse the MLX backend's polar calculator (refused here) and a Cartesian
! calculator refused for want of FFTW, the continuous evaluators are refused for want of FFTW alone, and the searches,
! made without MLX, evaluate nothing on a calculator without them
call pftc%new(parameters(pftsz=PH_PFTSZ, l_mlx=.true.), 2, [1, 2], [1, 2])
call pcont%new(pftc, cftc)
call check(index(pcont%message(), 'does not exist') > 0, 'polarft_cont_calc reports the MLX backend''s refusal: '// &
    &pcont%message())
call pftc%new(parameters(pftsz=PH_PFTSZ, l_mlx=.false.), 2, [1, 2], [1, 2])
call pftc%new_grad_work()
call check(index(pftc%message(), 'need FFTW') > 0, 'the continuous evaluators are refused only for want of FFTW: '// &
    &pftc%message())
call cftc%new(1, 16, 2, params=parameters(l_mlx=.false.))
call pcont%new(pftc, cftc)
call check(index(pcont%message(), 'does not exist') > 0, 'polarft_cont_calc reports the Cartesian calculator''s '// &
    &'refusal: '//pcont%message())
plims(:, 1) = [-1._real32, -1._real32, 1._real32]
plims(:, 2) = [1._real32, 1._real32, real(2 * PH_PFTSZ, real32)]
call psrch%new_joint(pftc, plims, 10)
call check(len(psrch%message()) == 0, 'pftc_shsrch_grad is made without MLX: '//psrch%message())
call psrch%set_indices(1, 1)
pcxy = psrch%minimize_joint(pirot, [0._real32, 0._real32], .false., prot, evaluation_valid=pvalid, irot_in=1)
call check(.not. pvalid .and. pirot == 1, 'pftc_shsrch_grad evaluates nothing without the continuous evaluators')
call psrch%kill()
! the device rounds: the host backend is refused with its message and NaN, and a view round needs the device's
! Cartesian references
call check(.not. pftc%uses_device(), 'the host backend''s calculator does not use the device')
allocate(rnd%iptcl(1), rnd%iref(1), rnd%irot(1), rnd%x(5, 1))
rnd%iptcl = 1
rnd%iref  = 1
rnd%irot  = 1
rnd%x     = 0._real64
rnd%solve = POLAR_CONT_SOLVES%joint
call pftc%eval_round(rnd)
call check(index(pftc%message(), 'host backend') > 0 .and. ieee_is_nan(rnd%f(1)), &
    &'a device round on the host backend is refused with NaN: '//pftc%message())
allocate(rnd%rref(3, 3, 1))
rnd%rref = 0._real64
call pcont%new(pftc, cftc)
call pcont%eval_batch(rnd)
call check(len(pcont%message()) > 0, 'a view round of a calculator that does not exist is refused: '//pcont%message())
call pcont%kill()
call pftc%kill()
call cftc%kill()
! the resumable solve on a quadratic 1/2 (x - m)^T A (x - m) evaluated here, from the origin
qa = QOFF
do i = 1, 5
    qa(i, i) = QDIAG(i)
end do
lopt%scale  = [1._real64, 1._real64, 1._real64, 1._real64, 1._real64]
lopt%active = [.true., .true., .true., .true., .true.]
quad%x      = 0._real64
qg          = matmul(qa, quad%x - QMIN)
qf          = 0.5_real64 * dot_product(quad%x - QMIN, qg)
call check(lm_begin(lst, lopt, qf, qg, qa), 'the resumable solve begins on the quadratic')
do
    call lm_advance(lst, quad, req)
    if( req == LM_REQUEST_NONE ) exit
    qg = matmul(qa, quad%trial - QMIN)
    qf = 0.5_real64 * dot_product(quad%trial - QMIN, qg)
    call lm_answer(lst, quad, qf, qg, qa)
end do
call check(lst%outcome%status == LM_ACCEPTED .and. all(abs(quad%x - QMIN) < QTOL), &
    &'the resumable solve reaches the quadratic''s minimum without MLX')
! the gridding reconstructor: the MLX backend refused; the host route's table, and a team's bytes
call grec%new_accumulator(parameters(box=8), expand=.true.)
call check(index(grec%message(), 'built without MLX') > 0, 'reconstructor refuses the MLX backend: '//grec%message())
call grec%kill()
gbuild = make_reconstructor_host_builder()
call calc_3Drec(parameters(box=RH_BOX, nthr=1, l_mlx=.false.), gbuild, RH_NPTCLS, [(i, i = 1, RH_NPTCLS)], gone)
call check(len(gone%msg) == 0, 'calc_3Drec runs the host route: '//gone%msg)
if( len(gone%msg) == 0 ) call write_reconstructor_host_table(gone)
call calc_3Drec(parameters(box=RH_BOX, nthr=NTEAM, l_mlx=.false.), gbuild, RH_NPTCLS, [(i, i = 1, RH_NPTCLS)], gteam)
call check(len(gteam%msg) == 0, 'a team of four runs the host route: '//gteam%msg)
if( len(gone%msg) == 0 .and. len(gteam%msg) == 0 ) call check(all(transfer(gone%cmat, 1, 2 * size(gone%cmat)) == &
    &transfer(gteam%cmat, 1, 2 * size(gteam%cmat))) .and. all(transfer(gone%rho, 1, size(gone%rho)) == &
    &transfer(gteam%rho, 1, size(gteam%rho))), 'a team of four fills the gridding reconstructor''s stored halves '// &
    &'with the bytes of one thread')
! the connected chain on a minimal fixture: the GPU's setting reports the polar calculator's refusal of the MLX
! backend, the CPU route's a refusal for want of FFTW; a stage after a refused new does nothing
hfx%spec = hybrid_fixture_spec(box=8, nptcls=2, nrefs=2, pftsz=8, kfromto=[2, 3])
hfx%id   = [1, 2]
hfx%half = [1, 2]
allocate(hfx%sigma2(2:3, 2), hfx%psigma2(2:3, 2), source=1._real32)
call hc%new(hybrid_cycle_spec(l_gpu=.true.), hfx)
call check(index(hc%message(), 'built without MLX') > 0, 'hybrid_cycle reports the MLX backend''s refusal: '// &
    &hc%message())
call hc%new(hybrid_cycle_spec(), hfx)
call check(index(hc%message(), 'FFTW') > 0, 'hybrid_cycle''s CPU route is refused for want of FFTW: '//hc%message())
call hc%iterate()
call check(index(hc%message(), 'no chain (new)') > 0, 'hybrid_cycle''s stages after a refused new do nothing: '// &
    &hc%message())
call hc%kill()
call check_fftw_stub()
if( nfailed > 0 )then
    write(*,'(a,i0,a)') 'mlxf_offstate_exec: FAILED (', nfailed, ' checks)'
    error stop 1
endif
write(*,'(a)') 'mlxf_offstate_exec: passed'

contains

    ! the host transform's stub branch: built without FFTW, a plan is refused with the message that names the install
    subroutine check_fftw_stub
        type(fftw_plan)               :: plan
        type(polarft_calc)            :: fcalc
        character(len=:), allocatable :: msg
        call plan%new_rows(fftw_rows_spec(n=2 * PH_PFTSZ), msg)
        call check(.not. fftw_available() .and. msg == FFTW_MISSING .and. .not. plan%exists(), 'the host '// &
            &'transform refuses a plan without FFTW: '//msg)
        call fcalc%new(parameters(pftsz=PH_PFTSZ, l_mlx=.false., l_fft=.true.), 2, [1, 2], [1, 2])
        call check(index(fcalc%message(), 'FFTW') > 0, 'polarft_calc refuses FFTW''s inverse transform (l_fft) '// &
            &'without FFTW: '//fcalc%message())
        call fcalc%kill()
    end subroutine check_fftw_stub

    subroutine check( ok, what )
        logical,          intent(in) :: ok
        character(len=*), intent(in) :: what
        if( ok )then
            write(*,'(a)') 'ok:   '//what
        else
            write(*,'(a)') 'FAIL: '//what
            nfailed = nfailed + 1
        endif
    end subroutine check

end program mlxf_offstate_exec
