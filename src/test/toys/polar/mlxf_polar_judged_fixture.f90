!@descr: the judged set of the toy's shift searches (test only): the chain's noisy polar fixture at the bench's geometry, the dense table's screens and the neighbourhood's window maps, every search's control beside the oracle of its cell, and the four quantities against the oracle
! The particles are the connected chain's fixture (a phantom's projections with a CTF, a planted shift and noise at the
! band's mean power a pixel, or none), at the match workflow's bench geometry; the references are the phantom's
! sections by the toy's projector. A host calculator of the team fills the dense table under SIMPLE's map path (the
! window for every particle). A dense search is one of a particle's screened best; a neighbourhood search one of its
! JUDGED_NEIGH_REFS best references by the row, from that pair's window map's mode. Each search is the control,
! minimize_in_cell from the cell, and the oracle of the same cell; the team runs them, a search a thread.
module mlxf_polar_judged_fixture
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
!$ use omp_lib,                  only: omp_get_max_threads, omp_get_thread_num
use mlxf_test_defs,              only: WORKFLOW_SIZES, WORKFLOW_MATCH_PROJS_NS, WORKFLOW_MATCH_TRS, &
                                       WORKFLOW_MATCH_SHIFT_SIGMA, WORKFLOW_MATCH_SMPD, WORKFLOW_MATCH_SHSIG, &
                                       JUDGED_SEED, JUDGED_NSEARCH, JUDGED_NEIGH_REFS, JUDGED_REF_CHUNK, &
                                       JUDGED_LOGP_TOL, JUDGED_PERCENTILE, JUDGED_DENSE, JUDGED_NEIGH, SHIFTMAP_WINDOW, &
                                       PFTC_BLOCK_NB, POLAR_CONT_MAXITS, OSMPL_PAD_FAC, OBJFUN_EUCLID, parameters, &
                                       hybrid_fixture_spec, hybrid_fixture, prob_screen, judged_search, &
                                       judged_measures, oracle_polar_cell_spec, oracle_polar_cell_result, &
                                       JUDGED_NFORMS, CELL_FORMS, judged_profile, JUDGED_SCREEN_NPTCLS, &
                                       JUDGED_SCREEN_WINDOW, JUDGED_SCREEN_DISK, JUDGED_SCREEN_DRAWS, &
                                       judged_screen_counts, WORKFLOW_MATCH_BT, WORKFLOW_MATCH_RT, POLAR_DIST_VALID, &
                                       prob_dense_entry, prob_refined_entry, polar_cell_batch
use mlxf_test_random,            only: set_fixed_seed, seeded_random
use mlxf_test_fftw,              only: fftw_available
use mlxf_toy_polarft_calc,       only: polarft_calc, vol_pad2ref_pfts_opt
use mlxf_toy_projector,          only: projector
use mlxf_toy_eul_prob_tab,       only: eul_prob_tab
use mlxf_toy_eul_prob_tab_utils, only: posterior_temperature, eulprob_dist_switch, disk_radius_px
use mlxf_toy_pftc_shsrch_grad,   only: pftc_shsrch_grad
use mlxf_oracle_hybrid_fixture,  only: hybrid_fixture_make
use mlxf_oracle_polar_objfun,    only: oracle_polar_pair, oracle_polar_cell_work, oracle_polar_cell, &
                                       oracle_polar_cell_loss
implicit none

public :: judged_set, judged_measure, judged_screen
private

real(real64), parameter :: PI = acos(-1._real64)

! a thread's work: its search, its oracle pair and the oracle's work, the pair's rings in double precision, and each
! form's thread-seconds and scans
type :: thread_work
    type(pftc_shsrch_grad)       :: srch
    type(oracle_polar_pair)      :: pair
    type(oracle_polar_cell_work) :: cw
    complex(real64), allocatable :: rd(:,:), xd(:,:)
    real(real64),    allocatable :: cd(:,:), sd(:)
    real(real64)                 :: secs(JUDGED_NFORMS)     = 0._real64
    integer(int64)               :: scans(2, JUDGED_NFORMS) = 0_int64
end type thread_work

! the fill's rows the searches start from: the window map's step, the dense case's particles, prob_beta, each
! particle's inverse temperature, the rows' distances at the origin, each pair's least distance over the rotations,
! and each particle's column of them
type :: fill_rows
    real(real32)              :: step = 0._real32
    integer                   :: nd   = 0
    real(real64)              :: beta = 0._real64
    real(real32), allocatable :: temps(:), dists(:,:), dmin(:,:)
    integer,      allocatable :: col(:)
end type fill_rows

contains

    ! the judged set of seed (1 to JUDGED_NSEEDS), with the fixture's noise or without: JUDGED_NSEARCH dense
    ! searches, then as many neighbourhood ones, each with every form's and the oracle's answers; prof holds the
    ! forms' thread-seconds and scans; msg the first refusal
    subroutine judged_set( seed, l_noise, searches, prof, msg )
        integer,                          intent(in)  :: seed
        logical,                          intent(in)  :: l_noise
        type(judged_search), allocatable, intent(out) :: searches(:)
        type(judged_profile),             intent(out) :: prof
        character(len=:),    allocatable, intent(out) :: msg
        type(hybrid_fixture)              :: fx
        type(parameters)                  :: params
        type(polarft_calc),       target  :: pftc
        type(eul_prob_tab)                :: tab
        type(thread_work),    allocatable :: tw(:)
        type(fill_rows)                   :: rows
        complex(real32),      allocatable :: refs(:,:,:)
        real(real32),         allocatable :: temps(:), dists(:,:), dmin(:,:)
        integer,              allocatable :: irots(:,:), order(:), col(:)
        real(real64),         allocatable :: wk(:,:)
        real(real32)                      :: step
        integer                           :: iws, n, nk, nd, np, nthr, i, k, h, it, kfrom, kto, nrefs, pftsz
        msg  = ''
        prof = judged_profile()
        iws  = 0
        do i = 1, size(WORKFLOW_SIZES)
            if( WORKFLOW_SIZES(i)%workflow == 'match' .and. WORKFLOW_SIZES(i)%size == 'bench' ) iws = i
        end do
        n     = WORKFLOW_SIZES(iws)%box
        kfrom = WORKFLOW_SIZES(iws)%kfrom
        kto   = WORKFLOW_SIZES(iws)%kto
        nrefs = WORKFLOW_SIZES(iws)%nrefs
        pftsz = WORKFLOW_SIZES(iws)%pftsz
        nk    = kto - kfrom + 1
        nd    = ceiling(real(JUDGED_NSEARCH, real64) / real(WORKFLOW_MATCH_PROJS_NS, real64))
        np    = nd + ceiling(real(JUDGED_NSEARCH, real64) / real(JUDGED_NEIGH_REFS, real64))
        nthr  = 1
        !$ nthr = omp_get_max_threads()
        call hybrid_fixture_make(hybrid_fixture_spec(box=n, nptcls=np, nrefs=nrefs, pftsz=pftsz, kfromto=[kfrom, kto], &
            &seed=JUDGED_SEED + seed, l_noise=l_noise), fx)
        params = parameters(pftsz=pftsz, box=n, nthr=nthr, nspace=nrefs, nstates=1, box_crop=n, l_mlx=.false., &
            &l_fft=.true.)
        params%trs         = WORKFLOW_MATCH_TRS
        params%shift_sigma = WORKFLOW_MATCH_SHIFT_SIGMA
        params%smpd        = WORKFLOW_MATCH_SMPD
        call make_refs(fx, params, refs, msg)
        if( len(msg) > 0 ) return
        ! the host calculator: its continuous evaluators first, both halves' references, the particles
        call pftc%new(params, nrefs, [fx%id(1), fx%id(np)], [kfrom, kto])
        allocate(wk(nk, 2))
        do h = 1, 2
            do k = 1, nk
                wk(k, h) = real(kfrom + k - 1, real64) / real(fx%psigma2(kfrom + k - 1, h), real64)
            end do
        end do
        if( ok(pftc%message()) ) call pftc%set_sigma2_weights(wk)
        if( ok(pftc%message()) ) call pftc%new_grad_work()
        do h = 1, 2
            do k = 1, nrefs
                if( ok(pftc%message()) ) call pftc%set_ref_pft(k, cmplx(refs(:, :, k), kind=real64), h == 1)
            end do
        end do
        if( ok(pftc%message()) ) call pftc%memoize_refs()
        do i = 1, np
            if( ok(pftc%message()) ) call pftc%set_eo(fx%id(i), fx%half(i) == 1)
            if( ok(pftc%message()) ) call pftc%set_ptcl_ctfmat(fx%id(i), fx%pctf(:, :, i))
            if( ok(pftc%message()) ) call pftc%set_ptcl_pft(fx%id(i), fx%pft(:, :, i))
        end do
        if( ok(pftc%message()) ) call pftc%memoize_ptcls()
        if( .not. ok(pftc%message()) ) return
        ! SIMPLE's temperatures, and the dense table under the map path, screened
        allocate(temps(np))
        do i = 1, np
            temps(i) = real(params%prob_beta * real(posterior_temperature(pftc%wsqsum_ptcl_band(fx%id(i), kto), pftsz), &
                &real64), real32)
        end do
        call tab%new_pipeline(params, pftc, fx%id)
        if( ok(tab%message()) ) call tab%set_draw_keys(JUDGED_SEED + seed, [(k, k = 1, nrefs)])
        if( ok(tab%message()) ) call tab%set_temps(temps)
        if( ok(tab%message()) ) call tab%set_fill_options(PFTC_BLOCK_NB, 1, .false., .false.)
        if( ok(tab%message()) ) call tab%set_iteration_model(WORKFLOW_MATCH_PROJS_NS, 0._real32)
        if( ok(tab%message()) ) call tab%set_map_path(spread(WORKFLOW_MATCH_SHSIG, 1, np), pftc, deferred=.true.)
        ! the host's fill keeps the rows' minima on the map path: every form reads the same fill and screen
        if( ok(tab%message()) ) call tab%fill_tab_range(1, np)
        if( ok(tab%message()) ) call tab%screen_batch()
        if( .not. ok(tab%message()) ) return
        call tab%batch_row_minima(dmin)
        call tab%batch_entries(dists, irots, order)
        allocate(col(np))
        do k = 1, size(order)
            col(order(k)) = k
        end do
        step = real(norm2(pftc%shiftmap_shift(SHIFTMAP_WINDOW, 2, 1) - pftc%shiftmap_shift(SHIFTMAP_WINDOW, 1, 1)), real32)
        allocate(searches(2 * JUDGED_NSEARCH))
        rows = fill_rows(step=step, nd=nd, beta=params%prob_beta, temps=temps, dists=dists, dmin=dmin, col=col)
        call dense_searches(tab, fx, rows, searches(1:JUDGED_NSEARCH))
        call neigh_searches(pftc, fx, rows, searches(JUDGED_NSEARCH + 1:))
        if( .not. ok(pftc%message()) ) return
        call patch_answers()
        if( len(msg) > 0 ) return
        ! the team's work, made before its region, then every search
        allocate(tw(nthr))
        do it = 1, nthr
            call tw(it)%srch%new_alternating(pftc, reshape([-WORKFLOW_MATCH_TRS, -WORKFLOW_MATCH_TRS, WORKFLOW_MATCH_TRS, &
                &WORKFLOW_MATCH_TRS], [2, 2]), maxits=POLAR_CONT_MAXITS)
            if( .not. ok(tw(it)%srch%message()) ) return
            allocate(tw(it)%rd(pftsz, nk), tw(it)%xd(pftsz, nk), tw(it)%cd(pftsz, nk), tw(it)%sd(nk))
            tw(it)%rd = (0._real64, 0._real64)
            tw(it)%xd = (0._real64, 0._real64)
            call tw(it)%pair%new(n, kfrom, tw(it)%rd, tw(it)%xd)
            call tw(it)%cw%new(pftsz, nk)
        end do
        !$omp parallel do num_threads(nthr) default(shared) private(k, it) schedule(dynamic) proc_bind(close)
        do k = 1, size(searches)
            it = 1
            !$ it = omp_get_thread_num() + 1
            call one_search(searches(k), tw(it), fx, refs)
        end do
        !$omp end parallel do
        do it = 1, nthr
            prof%secs  = prof%secs + tw(it)%secs
            prof%scans = prof%scans + tw(it)%scans
            call tw(it)%srch%kill()
            call tw(it)%pair%kill()
            call tw(it)%cw%kill()
        end do
        ! the deferred map path is closed by kill: the driver's own refinements are not the set's
        call tab%kill()
        call pftc%kill()

      contains

        ! keeps the first refusal in msg; true when there is none
        logical function ok( m )
            character(len=*), intent(in) :: m
            if( len(msg) == 0 .and. len(m) > 0 ) msg = m
            ok = len(msg) == 0
        end function ok

        ! the patch's answer of every search with a cell, before the team's region: one batch on a calculator of the
        ! same weights, references and particles on the MLX backend (the default device), the origin's best from
        ! the row; its seconds are the calling thread's
        subroutine patch_answers()
            type(polarft_calc), target :: pdev
            type(pftc_shsrch_grad)     :: srch
            type(polar_cell_batch)     :: cb
            type(parameters)           :: pd
            integer,       allocatable :: who(:)
            integer(int64)             :: cnt, rate
            real(real64)               :: t0
            integer                    :: kk, hh, ii, m
            pd       = params
            pd%l_mlx = .true.
            call pdev%new(pd, nrefs, [fx%id(1), fx%id(np)], [kfrom, kto])
            if( ok(pdev%message()) ) call pdev%set_sigma2_weights(wk)
            if( ok(pdev%message()) ) call pdev%new_grad_work()
            do hh = 1, 2
                do kk = 1, nrefs
                    if( ok(pdev%message()) ) call pdev%set_ref_pft(kk, cmplx(refs(:, :, kk), kind=real64), hh == 1)
                end do
            end do
            if( ok(pdev%message()) ) call pdev%memoize_refs()
            do ii = 1, np
                if( ok(pdev%message()) ) call pdev%set_eo(fx%id(ii), fx%half(ii) == 1)
                if( ok(pdev%message()) ) call pdev%set_ptcl_ctfmat(fx%id(ii), fx%pctf(:, :, ii))
                if( ok(pdev%message()) ) call pdev%set_ptcl_pft(fx%id(ii), fx%pft(:, :, ii))
            end do
            if( ok(pdev%message()) ) call pdev%memoize_ptcls()
            if( ok(pdev%message()) ) call srch%new_alternating(pdev, reshape([-WORKFLOW_MATCH_TRS, -WORKFLOW_MATCH_TRS, &
                &WORKFLOW_MATCH_TRS, WORKFLOW_MATCH_TRS], [2, 2]), maxits=POLAR_CONT_MAXITS)
            if( .not. ok(pdev%message()) ) return
            if( .not. ok(srch%message()) ) return
            ! the searches one_search runs: those with a cell
            allocate(who(size(searches)))
            m = 0
            do kk = 1, size(searches)
                if( searches(kk)%irot_cell < 1 .or. searches(kk)%irot_cell > 2 * pftsz .or. &
                    &.not. all(abs(searches(kk)%cell) < huge(1._real32)) .or. .not. searches(kk)%step > 0._real32 ) cycle
                m      = m + 1
                who(m) = kk
            end do
            if( m > 0 )then
                allocate(cb%iptcl(m), cb%iref(m), cb%xy(2, m), cb%origin_corr(m))
                do kk = 1, m
                    cb%iptcl(kk)       = searches(who(kk))%pid
                    cb%iref(kk)        = searches(who(kk))%iref
                    cb%xy(:, kk)       = searches(who(kk))%cell
                    cb%origin_corr(kk) = searches(who(kk))%origin_best
                end do
                cb%step = step
                call system_clock(cnt, rate)
                t0 = real(cnt, real64) / real(rate, real64)
                call srch%minimize_in_cell_batch(cb)
                call system_clock(cnt)
                prof%secs(CELL_FORMS%patch) = real(cnt, real64) / real(rate, real64) - t0
                if( ok(srch%message()) )then
                    do kk = 1, m
                        searches(who(kk))%irot_s(CELL_FORMS%patch)  = cb%irot_out(kk)
                        searches(who(kk))%score_s(CELL_FORMS%patch) = cb%cxy(1, kk)
                        searches(who(kk))%u_s(:, CELL_FORMS%patch)  = real(cb%cxy(2:3, kk), real64)
                        searches(who(kk))%l_s(CELL_FORMS%patch)     = cb%refined(kk)
                    end do
                endif
            endif
            call srch%kill()
            call pdev%kill()
        end subroutine patch_answers

    end subroutine judged_set

    ! the screen by the rows of shifted particles beside SIMPLE's maps, on JUDGED_SCREEN_NPTCLS noisy particles of
    ! seed and one grid (the window: the fixture's planted shifts and the bench's prior width; the disk: a first
    ! centring, every particle under the map's prior, its shift drawn from that prior, a normal of shift_sigma cut at
    ! the disk's radius). The rows are the device's in both fills (the MLX backend on the default device) and the
    ! searches the host's; the first fill screens with SIMPLE's maps on the host route, the second with the rows, each
    ! to the end of the pass. msg holds the first refusal
    subroutine judged_screen( seed, grid, cnt, msg )
        integer,                       intent(in)  :: seed, grid
        type(judged_screen_counts),    intent(out) :: cnt
        character(len=:), allocatable, intent(out) :: msg
        type(hybrid_fixture)             :: fx
        type(parameters)                 :: params, params_h
        type(polarft_calc),       target :: pdev, phost
        type(eul_prob_tab)               :: tab
        type(prob_screen)                :: scr(2)
        complex(real32),          allocatable :: refs(:,:,:)
        real(real32),             allocatable :: temps(:), shsig(:)
        real(real64),             allocatable :: wk(:,:)
        type(prob_dense_entry),   allocatable :: rows(:,:,:)
        type(prob_refined_entry), allocatable :: refd(:)
        type(prob_screen),        allocatable :: scrs(:,:)
        integer(int64)                   :: nm0, ns0, nm1, ns1, scans(2)
        real(real64)                     :: secs(3), lm(2), dlp, t
        integer                          :: iws, n, nk, np, nthr, i, k, h, kfrom, kto, nrefs, pftsz, fill, nref, r, jb
        logical                          :: l_window
        msg = ''
        cnt = judged_screen_counts()
        if( grid /= JUDGED_SCREEN_WINDOW .and. grid /= JUDGED_SCREEN_DISK )then
            msg = 'judged_screen: the grid is the window or the disk'
            return
        endif
        if( .not. fftw_available() )then
            msg = 'judged_screen: the host maps and the searches need FFTW'
            return
        endif
        l_window = grid == JUDGED_SCREEN_WINDOW
        iws      = 0
        do i = 1, size(WORKFLOW_SIZES)
            if( WORKFLOW_SIZES(i)%workflow == 'match' .and. WORKFLOW_SIZES(i)%size == 'bench' ) iws = i
        end do
        n     = WORKFLOW_SIZES(iws)%box
        kfrom = WORKFLOW_SIZES(iws)%kfrom
        kto   = WORKFLOW_SIZES(iws)%kto
        nrefs = WORKFLOW_SIZES(iws)%nrefs
        pftsz = WORKFLOW_SIZES(iws)%pftsz
        nk    = kto - kfrom + 1
        np    = JUDGED_SCREEN_NPTCLS
        nthr  = 1
        !$ nthr = omp_get_max_threads()
        ! the disk's particles carry no planted shift of the fixture's: theirs is drawn from the prior below
        call hybrid_fixture_make(hybrid_fixture_spec(box=n, nptcls=np, nrefs=nrefs, pftsz=pftsz, kfromto=[kfrom, kto], &
            &seed=JUDGED_SEED + seed, l_noise=.true., l_shift=l_window), fx)
        params_h = parameters(pftsz=pftsz, box=n, nthr=nthr, nspace=nrefs, nstates=1, box_crop=n, l_mlx=.false., &
            &l_fft=.true.)
        params_h%trs         = WORKFLOW_MATCH_TRS
        params_h%shift_sigma = WORKFLOW_MATCH_SHIFT_SIGMA
        params_h%smpd        = WORKFLOW_MATCH_SMPD
        params               = params_h
        params%l_mlx         = .true.
        if( .not. l_window ) call draw_prior_shifts(fx, params_h, JUDGED_SEED + JUDGED_SCREEN_DRAWS + seed)
        call make_refs(fx, params_h, refs, msg)
        if( len(msg) > 0 ) return
        allocate(wk(nk, 2))
        do h = 1, 2
            do k = 1, nk
                wk(k, h) = real(kfrom + k - 1, real64) / real(fx%psigma2(kfrom + k - 1, h), real64)
            end do
        end do
        ! the fill's calculator on the MLX backend and the searches' on the host, of the same references and particles
        call pdev%new(params, nrefs, [fx%id(1), fx%id(np)], [kfrom, kto])
        if( ok(pdev%message()) ) call pdev%set_tile_plan(WORKFLOW_MATCH_BT, WORKFLOW_MATCH_RT)
        if( ok(pdev%message()) ) call feed(pdev)
        if( ok(pdev%message()) ) call phost%new(params_h, nrefs, [fx%id(1), fx%id(np)], [kfrom, kto])
        if( ok(phost%message()) ) call phost%new_grad_work()
        if( ok(phost%message()) ) call feed(phost)
        if( .not. ok(phost%message()) ) return
        allocate(temps(np), shsig(np), rows(nrefs, np, 2), refd(WORKFLOW_MATCH_PROJS_NS), scrs(np, 2))
        do i = 1, np
            temps(i) = real(params%prob_beta * real(posterior_temperature(phost%wsqsum_ptcl_band(fx%id(i), kto), pftsz), &
                &real64), real32)
        end do
        shsig = merge(WORKFLOW_MATCH_SHSIG, -1._real32, l_window)
        call tab%new_pipeline(params, pdev, fx%id)
        if( ok(tab%message()) ) call tab%set_draw_keys(JUDGED_SEED + seed, [(k, k = 1, nrefs)])
        if( ok(tab%message()) ) call tab%set_temps(temps)
        if( ok(tab%message()) ) call tab%set_fill_options(WORKFLOW_MATCH_BT, 1, .false., .false.)
        if( ok(tab%message()) ) call tab%set_iteration_model(WORKFLOW_MATCH_PROJS_NS, 0._real32)
        do fill = 1, 2
            if( ok(tab%message()) ) call tab%set_map_path(shsig, phost, host_maps=.true.)
            if( ok(tab%message()) .and. fill == 2 ) call tab%set_screen_rows(l_window, .not. l_window)
            call tab%map_path_profile(nm0, ns0, scans, secs)
            if( ok(tab%message()) ) call tab%fill_tab_range(1, np)
            if( .not. ok(tab%message()) ) return
            call tab%map_path_profile(nm1, ns1, scans, secs)
            cnt%nmaps(fill) = nm1 - nm0
            cnt%nsrch(fill) = ns1 - ns0
            do i = 1, np
                call tab%get_row(i, rows(:, i, fill), refd, nref)
                call tab%batch_screen(i, scrs(i, fill))
            end do
        end do
        ! the counts of the form (fill 2) against the maps (fill 1)
        cnt%nptcls = np
        do i = 1, np
            scr = scrs(i, :)
            t   = real(temps(i), real64)
            if( scr(1)%npool == scr(2)%npool )then
                if( all(scr(1)%pool == scr(2)%pool) ) cnt%same_pool = cnt%same_pool + 1
            endif
            do jb = 1, scr(1)%nbest
                r = scr(1)%best(jb)
                if( scr(1)%loss(r) >= huge(1._real32) / 2._real32 ) cycle
                if( .not. any(scr(2)%best(1:scr(2)%nbest) == r) ) cycle
                if( scr(2)%loss(r) >= huge(1._real32) / 2._real32 ) cycle
                cnt%npairs = cnt%npairs + 1
                dlp        = t * (real(rows(r, i, 2)%dist, real64) - real(rows(r, i, 1)%dist, real64))
                if( dlp > JUDGED_LOGP_TOL ) cnt%worse = cnt%worse + 1
                if( dlp < -JUDGED_LOGP_TOL ) cnt%better = cnt%better + 1
            end do
            do fill = 1, 2
                lm(fill) = log_mass(rows(:, i, fill)%dist, t)
            end do
            if( lm(2) - lm(1) < -JUDGED_LOGP_TOL ) cnt%lower = cnt%lower + 1
            if( lm(2) - lm(1) > JUDGED_LOGP_TOL ) cnt%higher = cnt%higher + 1
            do r = 1, nrefs
                if( scr(1)%sdev(r) < 0._real32 .or. scr(2)%sdev(r) < 0._real32 ) cycle
                cnt%nwidths    = cnt%nwidths + 1
                cnt%width_diff = cnt%width_diff + abs(real(scr(2)%sdev(r), real64) - real(scr(1)%sdev(r), real64))
                cnt%width_maps = cnt%width_maps + real(scr(1)%sdev(r), real64)
            end do
        end do
        call tab%kill()
        call pdev%kill()
        call phost%kill()

      contains

        ! keeps the first refusal in msg; true when there is none
        logical function ok( m )
            character(len=*), intent(in) :: m
            if( len(msg) == 0 .and. len(m) > 0 ) msg = m
            ok = len(msg) == 0
        end function ok

        ! the shell weights, both halves' references and the particles on calculator pc, memoized
        subroutine feed( pc )
            type(polarft_calc), intent(inout) :: pc
            integer :: hh, kk, ii
            call pc%set_sigma2_weights(wk)
            do hh = 1, 2
                do kk = 1, nrefs
                    if( len(pc%message()) == 0 ) call pc%set_ref_pft(kk, cmplx(refs(:, :, kk), kind=real64), hh == 1)
                end do
            end do
            if( len(pc%message()) == 0 ) call pc%memoize_refs()
            do ii = 1, np
                if( len(pc%message()) == 0 ) call pc%set_eo(fx%id(ii), fx%half(ii) == 1)
                if( len(pc%message()) == 0 ) call pc%set_ptcl_ctfmat(fx%id(ii), fx%pctf(:, :, ii))
                if( len(pc%message()) == 0 ) call pc%set_ptcl_pft(fx%id(ii), fx%pft(:, :, ii))
            end do
            if( len(pc%message()) == 0 ) call pc%memoize_ptcls()
        end subroutine feed

    end subroutine judged_screen

    ! the log of a row's summed posterior mass, the sum over its valid entries of exp(-t dist), in double precision
    pure function log_mass( dist, t ) result(lm)
        real(real32), intent(in) :: dist(:)
        real(real64), intent(in) :: t
        real(real64) :: lm, dmin
        dmin = real(minval(dist), real64)
        lm   = -t * dmin + log(sum(exp(-t * (real(dist, real64) - dmin)), mask=dist < POLAR_DIST_VALID))
    end function log_mass

    ! every particle of the fixture shifted by a draw of the map's prior, a normal of width shift_sigma (pixels) on
    ! each axis cut at the disk's radius: its polar samples times the shift's phase, as the calculator shifts a ring
    subroutine draw_prior_shifts( fx, params, seed )
        type(hybrid_fixture), intent(inout) :: fx
        type(parameters),     intent(in)    :: params
        integer,              intent(in)    :: seed
        real(real32) :: u(2)
        real(real64) :: sigma_px, disk, s(2), theta, arg, rad
        integer      :: i, j, k, pftsz
        sigma_px = real(params%shift_sigma, real64) / real(params%smpd, real64)
        disk     = real(disk_radius_px(params%shift_sigma, params%smpd, params%box), real64)
        pftsz    = fx%spec%pftsz
        call set_fixed_seed(seed)
        do i = 1, fx%spec%nptcls
            ! Box and Muller's pair of normals, drawn again while it falls beyond the disk
            do
                call seeded_random(u)
                rad = sigma_px * sqrt(-2._real64 * log(max(real(u(1), real64), tiny(1._real64))))
                s   = rad * [cos(2._real64 * PI * real(u(2), real64)), sin(2._real64 * PI * real(u(2), real64))]
                if( rad <= disk ) exit
            end do
            fx%shift(:, i) = s
            do k = fx%spec%kfromto(1), fx%spec%kfromto(2)
                do j = 1, pftsz
                    theta = PI * real(j - 1, real64) / real(pftsz, real64)
                    arg   = 2._real64 * PI * real(k, real64) / real(fx%spec%box, real64) * (s(1) * sin(theta) - s(2) * &
                        &cos(theta))
                    fx%pft(j, k, i) = fx%pft(j, k, i) * cmplx(cos(arg), sin(arg), real32)
                end do
            end do
        end do
    end subroutine draw_prior_shifts

    ! the phantom's sections of every reference by the toy's projector (the chain's preparation of a half), projected
    ! JUDGED_REF_CHUNK at a time on a calculator of that many and read while they are staged
    subroutine make_refs( fx, params, refs, msg )
        type(hybrid_fixture),            intent(in)    :: fx
        type(parameters),                intent(in)    :: params
        complex(real32),    allocatable, intent(out)   :: refs(:,:,:)
        character(len=:),   allocatable, intent(inout) :: msg
        type(projector)              :: vol, vol_pad
        type(polarft_calc)           :: pc
        type(parameters)             :: pp
        complex(real32), allocatable :: pft(:,:)
        integer                      :: n, nrefs, r0, j
        n     = fx%spec%box
        nrefs = fx%spec%nrefs
        if( mod(nrefs, JUDGED_REF_CHUNK) /= 0 )then
            msg = 'judged_set: the references are not a whole number of chunks'
            return
        endif
        allocate(refs(fx%spec%pftsz, fx%spec%kfromto(1):fx%spec%kfromto(2), nrefs), &
            &pft(fx%spec%pftsz, fx%spec%kfromto(1):fx%spec%kfromto(2)))
        call vol%new([n, n, n], 1._real32, params=parameters(nthr=params%nthr, l_mlx=.false.))
        if( len(vol%message()) == 0 ) call vol%set_rmat(fx%phantom, .false.)
        if( len(vol%message()) == 0 ) call vol_pad%new(OSMPL_PAD_FAC * [n, n, n], 1._real32, params=params)
        if( len(vol%message()) == 0 .and. len(vol_pad%message()) == 0 ) call vol%pad_fft(vol_pad)
        if( len(vol%message()) == 0 .and. len(vol_pad%message()) == 0 ) call vol_pad%expand_cmat()
        if( len(vol%message()) > 0 .or. len(vol_pad%message()) > 0 )then
            msg = 'judged_set: the projector: '//vol%message()//vol_pad%message()
            return
        endif
        pp        = params
        pp%nspace = JUDGED_REF_CHUNK
        call pc%new(pp, JUDGED_REF_CHUNK, [1, 1], fx%spec%kfromto)
        do r0 = 1, nrefs, JUDGED_REF_CHUNK
            if( len(pc%message()) == 0 ) call vol_pad2ref_pfts_opt(pc, vol_pad, fx%rref(:, :, r0:r0 + JUDGED_REF_CHUNK - &
                &1), 1, .true.)
            do j = 1, JUDGED_REF_CHUNK
                if( len(pc%message()) == 0 ) call pc%get_ref_pft(j, .true., pft)
                refs(:, :, r0 + j - 1) = pft
            end do
            if( len(pc%message()) == 0 ) call pc%memoize_refs()
        end do
        if( len(pc%message()) > 0 ) msg = 'judged_set: the references: '//pc%message()
        call pc%kill()
        call vol%kill()
        call vol_pad%kill()
    end subroutine make_refs

    ! the dense searches: the first particles' screened best, in the screen's order, JUDGED_NSEARCH in all (a pair
    ! without a finite screen loss is not refined, as the driver skips it)
    subroutine dense_searches( tab, fx, rows, s )
        type(eul_prob_tab),   intent(in)    :: tab
        type(hybrid_fixture), intent(in)    :: fx
        type(fill_rows),      intent(in)    :: rows
        type(judged_search),  intent(inout) :: s(:)
        type(prob_screen) :: scr
        integer           :: i, jb, ri, k
        k = 0
        do i = 1, rows%nd
            call tab%batch_screen(i, scr)
            do jb = 1, scr%nbest
                if( k == size(s) ) exit
                ri = scr%best(jb)
                if( scr%loss(ri) >= huge(1._real32) / 2._real32 ) cycle
                k    = k + 1
                s(k) = judged_search(icase=JUDGED_DENSE, pid=fx%id(i), iref=ri, irot_cell=scr%irot(ri), &
                    &cell=scr%xy(:, ri), step=rows%step, temp=real(rows%temps(i), real64), &
                    &stored=rows%dists(ri, rows%col(i)), origin_best=exp(-max(0._real32, rows%dmin(ri, rows%col(i)))))
            end do
        end do
    end subroutine dense_searches

    ! the neighbourhood searches: each later particle's JUDGED_NEIGH_REFS best references by the row (the lower index
    ! first among equals), one window map each at the driver's screen temperature, the search from the map's mode
    subroutine neigh_searches( pftc, fx, rows, s )
        type(polarft_calc),   intent(inout) :: pftc
        type(hybrid_fixture), intent(in)    :: fx
        type(fill_rows),      intent(in)    :: rows
        type(judged_search),  intent(inout) :: s(:)
        real(real64), allocatable :: tphys(:)
        real(real32), allocatable :: loss(:), row(:)
        integer,      allocatable :: iref(:), iptcl(:), irot(:), irho(:), ialpha(:), kk(:)
        real(real64)              :: xy(2), beta, tp
        integer                   :: i, h, k, m, nd, kscreen, np, j, r, n1
        nd      = rows%nd
        beta    = rows%beta
        kscreen = pftc%shiftmap_kstop(SHIFTMAP_WINDOW)
        np      = size(s)
        allocate(iref(np), iptcl(np), irot(np), irho(np), ialpha(np), kk(np), tphys(np), loss(np), &
            &row(size(rows%dists, 1)))
        irot   = 0
        irho   = 0
        ialpha = 0
        ! the pairs of half 1, then of half 2: a call of the maps reads one half
        m  = 0
        n1 = 0
        do h = 1, 2
            do i = nd + 1, size(rows%col)
                if( fx%half(i) /= h ) cycle
                row = rows%dists(:, rows%col(i))
                tp  = real(posterior_temperature(pftc%wsqsum_ptcl_band(fx%id(i), kscreen), pftc%get_pftsz()), real64)
                do j = 1, JUDGED_NEIGH_REFS
                    if( m == np ) exit
                    r        = minloc(row, dim=1)
                    row(r)   = huge(1._real32)
                    m        = m + 1
                    kk(m)    = i
                    iref(m)  = r
                    iptcl(m) = fx%id(i)
                    tphys(m) = tp
                end do
            end do
            if( h == 1 ) n1 = m
        end do
        call map_pairs(1, n1)
        call map_pairs(n1 + 1, m)
        if( len(pftc%message()) > 0 ) return
        do k = 1, m
            xy   = pftc%shiftmap_shift(SHIFTMAP_WINDOW, irho(k), ialpha(k))
            s(k) = judged_search(icase=JUDGED_NEIGH, pid=iptcl(k), iref=iref(k), irot_cell=irot(k), &
                &cell=real(xy, real32), step=rows%step, temp=real(rows%temps(kk(k)), real64), &
                &stored=rows%dists(iref(k), rows%col(kk(k))), origin_best=exp(-max(0._real32, &
                &rows%dmin(iref(k), rows%col(kk(k))))))
        end do

      contains

        ! the window maps of the pairs k0..k1 (one half): the mode at the screen's temperature, no prior
        subroutine map_pairs( k0, k1 )
            integer, intent(in) :: k0, k1
            if( k1 < k0 .or. len(pftc%message()) > 0 ) return
            call pftc%gen_shiftmap(SHIFTMAP_WINDOW, iref(k0:k1), iptcl(k0:k1))
            if( len(pftc%message()) > 0 ) return
            call pftc%shiftmap_mode(SHIFTMAP_WINDOW, beta * tphys(k0:k1), 0._real64, irot(k0:k1), irho(k0:k1), &
                &ialpha(k0:k1), loss(k0:k1), temp_phys=tphys(k0:k1))
        end subroutine map_pairs

    end subroutine neigh_searches

    ! one search: every form from its cell on the thread's search (the control, the origin from the row; the patch's
    ! answer was made with its batch), each timed
    ! and its scans counted, and the oracle of the same cell on the thread's pair; each form's
    ! loss recomputed in double precision at its rotation and shift (the reference's axes), and the decisions each
    ! answer gives
    subroutine one_search( s, tw, fx, refs )
        type(judged_search),  intent(inout) :: s
        type(thread_work),    intent(inout) :: tw
        type(hybrid_fixture), intent(in)    :: fx
        complex(real32),      intent(in)    :: refs(:,:,:)
        type(oracle_polar_cell_spec)   :: spec
        type(oracle_polar_cell_result) :: res
        real(real32)                   :: cxy(3, JUDGED_NFORMS)
        real(real64)                   :: t0, ang, sref(2), c, sn, secs(3)
        integer(int64)                 :: cnt, rate, sc0(2), sc1(2)
        integer                        :: i, irot(JUDGED_NFORMS), nrots, j, f
        logical                        :: l_ref(JUDGED_NFORMS)
        s%valid = .false.
        i       = s%pid - fx%id(1) + 1
        nrots   = 2 * size(refs, 1)
        ! a cell without a mode (a map's refusal, a loss that is not finite) is not searched
        if( s%irot_cell < 1 .or. s%irot_cell > nrots .or. .not. all(abs(s%cell) < huge(1._real32)) .or. &
            &.not. s%step > 0._real32 ) return
        ! a shell at a time: a whole ring's conversion could make its temporary on the thread's stack
        do j = 1, size(refs, 2)
            tw%rd(:, j) = cmplx(refs(:, j, s%iref), kind=real64)
            tw%xd(:, j) = cmplx(fx%pft(:, fx%spec%kfromto(1) + j - 1, i), kind=real64)
            tw%cd(:, j) = real(fx%pctf(:, fx%spec%kfromto(1) + j - 1, i), real64)
            tw%sd(j)    = real(fx%psigma2(fx%spec%kfromto(1) + j - 1, fx%half(i)), real64)
        end do
        call tw%pair%load(tw%rd, tw%xd)
        call tw%pair%set_weights(tw%cd, tw%sd)
        ! every form from the cell
        do f = 1, JUDGED_NFORMS
            if( f == CELL_FORMS%patch )then
                ! the patch's answer was made with its batch
                irot(f)     = s%irot_s(f)
                cxy(1, f)   = s%score_s(f)
                cxy(2:3, f) = real(s%u_s(:, f), real32)
                l_ref(f)    = s%l_s(f)
                if( irot(f) < 1 ) return
                cycle
            endif
            call tw%srch%get_scan_profile(sc0, secs)
            call system_clock(cnt, rate)
            t0      = real(cnt, real64) / real(rate, real64)
            irot(f) = s%irot_cell
            call tw%srch%set_indices(s%iref, s%pid)
            if( f == CELL_FORMS%control )then
                call tw%srch%minimize_in_cell(irot(f), s%cell, s%step, cxy(:, f), l_ref(f))
            else
                call tw%srch%minimize_in_cell(irot(f), s%cell, s%step, cxy(:, f), l_ref(f), origin_corr=s%origin_best)
            endif
            call system_clock(cnt)
            tw%secs(f) = tw%secs(f) + real(cnt, real64) / real(rate, real64) - t0
            call tw%srch%get_scan_profile(sc1, secs)
            tw%scans(:, f) = tw%scans(:, f) + sc1 - sc0
            if( irot(f) < 1 .or. len(tw%srch%message()) > 0 ) return
        end do
        ! the oracle of the cell
        spec%cell = real(s%cell, real64)
        spec%step = real(s%step, real64)
        spec%lims = reshape([-1._real64, -1._real64, 1._real64, 1._real64], [2, 2]) * real(WORKFLOW_MATCH_TRS, real64)
        spec%disk = 0._real64
        call oracle_polar_cell(tw%pair, spec, tw%cw, res)
        if( res%irot < 1 ) return
        ! each form's shift back to the reference's axes at its rotation, and its loss there
        do f = 1, JUDGED_NFORMS
            ang         = 2._real64 * PI * real(irot(f) - 1, real64) / real(nrots, real64)
            c           = cos(ang)
            sn          = sin(ang)
            s%u_s(:, f) = real(cxy(2:3, f), real64)
            sref        = [s%u_s(1, f) * c + s%u_s(2, f) * sn, -s%u_s(1, f) * sn + s%u_s(2, f) * c]
            s%d_s(f)    = oracle_polar_cell_loss(tw%cw, irot(f), sref)
            s%irot_s(f) = irot(f)
            s%score_s(f) = cxy(1, f)
            s%l_s(f)    = l_ref(f)
            s%upd_s(f)  = l_ref(f) .or. eulprob_dist_switch(cxy(1, f), OBJFUN_EUCLID) < s%stored
        end do
        ! the oracle's shift in the particle's axes at its rotation
        ang        = 2._real64 * PI * real(res%irot - 1, real64) / real(nrots, real64)
        c          = cos(ang)
        sn         = sin(ang)
        s%irot_o   = res%irot
        s%d_o      = res%loss
        s%u_o      = [res%shift(1) * c - res%shift(2) * sn, res%shift(1) * sn + res%shift(2) * c]
        s%d_origin = res%loss_origin
        s%l_o      = res%loss < res%loss_origin
        s%upd_o    = s%l_o .or. res%loss < real(s%stored, real64)
        s%valid    = .true.
    end subroutine one_search

    ! the four quantities of form iform on the valid searches of case icase against the oracle
    function judged_measure( s, icase, iform ) result(m)
        type(judged_search), intent(in) :: s(:)
        integer,             intent(in) :: icase, iform
        type(judged_measures)     :: m
        real(real64), allocatable :: d(:)
        real(real64)              :: lp
        integer                   :: k, j, idx
        m = judged_measures()
        allocate(d(size(s)))
        do k = 1, size(s)
            if( .not. s(k)%valid .or. s(k)%icase /= icase ) cycle
            m%n      = m%n + 1
            lp       = s(k)%temp * (s(k)%d_s(iform) - s(k)%d_o)
            m%s1_max = max(m%s1_max, lp)
            if( lp > JUDGED_LOGP_TOL ) m%s1 = m%s1 + 1
            d(m%n) = norm2(s(k)%u_s(:, iform) - s(k)%u_o)
            if( s(k)%irot_s(iform) /= s(k)%irot_o ) m%s3 = m%s3 + 1
            if( (s(k)%l_s(iform) .neqv. s(k)%l_o) .or. (s(k)%upd_s(iform) .neqv. s(k)%upd_o) ) m%s4 = m%s4 + 1
        end do
        if( m%n < 1 ) return
        ! the distances in ascending order, the percentile by rank, and the next search's (the set's resolution)
        do k = 2, m%n
            lp = d(k)
            j  = k - 1
            do while( j >= 1 )
                if( .not. d(j) > lp ) exit
                d(j + 1) = d(j)
                j        = j - 1
            end do
            d(j + 1) = lp
        end do
        idx       = min(m%n, max(1, ceiling(JUDGED_PERCENTILE * real(m%n, real64))))
        m%s2      = d(idx)
        m%s2_next = d(min(m%n, idx + 1))
    end function judged_measure

end module mlxf_polar_judged_fixture
