!@descr: tests of the toy table driver: the fill's order, blocks and keyed draws, the two coarse maps set up by SIMPLE's rule, SIMPLE's map path against a brute-force replay of its rules, refusals
! The fixture is analytic (no random numbers): low-harmonic reference rings, angularly varying CTFs, particles
! as a reference of their half rotated, shifted to a cell of the window's grid and multiplied by their CTF. The
! dense entries are held to the construction (the known rotation) and, bit for bit, to the calculator scoring the
! same block with the oracle module's keyed variates; the maps to the direct residual at the returned cell,
! evaluated on the grid SIMPLE's rule gives, in real64, with no Bessel table and no transform.
module mlxf_toy_eul_prob_tab_tester
use, intrinsic :: iso_fortran_env, only: real32, real64
use mlxf,                       only: mlx_set_default_device, mlx_default_device, mlx_live_count, MLX_DEVICES, &
                                      mlx_metal_is_available
use mlxf_test_defs,             only: POLAR_MAP_CAP_L2, POLAR_MAP_SHIFT_TOL, POLARFT_MAP_FORMS, JUDGED_NSEEDS, &
                                      JUDGED_SCREEN_WINDOW, JUDGED_SCREEN_DISK, judged_screen_counts, SHIFTMAP_WINDOW, &
                                      SHIFTMAP_SCREEN, POLARFT_TAILS, PH_PFTSZ, PH_NREFS, PH_NPTCLS, POLAR_CONT_MAXITS, &
                                      parameters, polar_map_results, polarft_host_fixture, prob_dense_entry, &
                                      prob_refined_entry, prob_screen, polar_cell_batch
use mlxf_toy_polarft_calc,      only: polarft_calc
use mlxf_toy_eul_prob_tab,      only: eul_prob_tab
use mlxf_toy_pftc_shsrch_grad,  only: pftc_shsrch_grad
use mlxf_polarft_host_fixture,  only: make_polarft_host_fixture, polarft_host_calc
use mlxf_toy_polarft_workspace, only: tail_kernel_builds
use mlxf_polar_judged_fixture,  only: judged_screen
use mlxf_oracle_polar,          only: polar_full_ring, polar_keyed_u
use mlxf_test_utils,            only: assert_true, assert_int, device_name, bits_equal, test_devices, tests_run, &
                                      family_seeds
use mlxf_test_fftw,             only: fftw_available
use mlxf_test_reduce,           only: nan_max, nan_maxval
implicit none
private
public :: run_all_eul_prob_tab_tests, run_all_eul_prob_tab_screen_judged_tests

integer,      parameter :: NROT           = 24
integer,      parameter :: PFTSZ          = NROT / 2
integer,      parameter :: NK             = 4
integer,      parameter :: BOX            = 32
integer,      parameter :: NREF           = 5
integer,      parameter :: NPTCL          = 6
integer,      parameter :: NCAND          = 2
integer,      parameter :: SEED           = 7
! the window of the maps (pixels) and the shift prior's width; with the box and the shells 1..NK, SIMPLE's rule
! gives the band's last shell max(1 + 1, NK / 2), radii a step of BOX / KSCREEN / 4 apart out to the window, and
! the smallest count of directions of small prime factors at or above 2 ceiling(2 pi KSCREEN TRS / BOX) + 3
real(real32), parameter :: TRS            = 8._real32
real(real32), parameter :: SHIFT_SIGMA    = 4._real32
integer,      parameter :: KSCREEN        = 2
integer,      parameter :: NRHO           = 3
integer,      parameter :: NALPHA         = 12
real(real64), parameter :: RHO_STEP       = 4._real64
! the dense draws' inverse temperature: high enough that a draw is the minimising rotation
real(real32), parameter :: TEMP_SHARP     = 1.e4_real32
! the map path's case on the seeded host fixture (box 32): the references refined a particle, the window and the
! prior's width (pixels), the prior widths the particles take in turn (not yet centred: the disk under the prior; a
! narrow one: the window; a wide one: the disk without it), the host team of the searches
integer,      parameter :: MP_PROJS_NS    = 4
real(real32), parameter :: MP_TRS         = 4._real32
real(real32), parameter :: MP_SHIFT_SIGMA = 2._real32
real(real32), parameter :: MP_SHSIG(3)    = [-1._real32, 0.5_real32, 2._real32]
integer,      parameter :: MP_NTHR        = 4

! the analytic fixture: rings of the references (per half) and of the particles, the CTFs, the weights per half,
! each particle's source reference, rotation (0-based) and cell of the window's grid, and the tail's form
type :: tab_fixture
    real(real64)    :: w(NK, 2)
    complex(real32) :: rref(PFTSZ, NK, NREF, 2)
    complex(real32) :: x(PFTSZ, NK, NPTCL)
    real(real32)    :: ctf(PFTSZ, NK, NPTCL)
    integer         :: src(NPTCL), rot(NPTCL), irho(NPTCL), ialpha(NPTCL)
    integer         :: tail = POLARFT_TAILS%graph
end type tab_fixture

contains

    subroutine run_all_eul_prob_tab_tests
        integer, allocatable :: devs(:), seeds(:)
        integer              :: i, is, original
        write(*,'(a)') '**** running all eul_prob_tab tests ****'
        call test_devices(devs)
        original = mlx_default_device()
        seeds    = family_seeds()
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            write(*,'(a)') '  on the '//device_name(devs(i))
            call run_device_tests(devs(i), POLARFT_TAILS%graph)
            if( fftw_available() )then
                do is = 1, size(seeds)
                    call test_map_path(devs(i), seeds(is), 4)
                    call test_map_path(devs(i), seeds(is), 3)
                    call test_map_path(devs(i), seeds(is), 2)
                    call test_map_path(devs(i), seeds(is), 1)
                    if( i == 1 ) call test_map_path(devs(i), seeds(is), 0)
                end do
            else
                write(*,'(a)') 'SKIP: the map path''s searches need FFTW'
            endif
            if( devs(i) == MLX_DEVICES%gpu )then
                ! the fused form where MLX builds its kernel
                if( tail_kernel_builds() )then
                    write(*,'(a)') '  on the gpu, with the fused tail'
                    call run_device_tests(devs(i), POLARFT_TAILS%metal)
                else
                    write(*,'(a)') 'SKIP: MLX refuses the fused form''s kernel here: the fused tail'
                endif
            endif
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_eul_prob_tab_tests

    ! the screen by the rows of shifted particles judged beside SIMPLE's maps after the refinement (named only: it
    ! fills the bench's table for JUDGED_SCREEN_NPTCLS noisy particles twice on each of JUDGED_NSEEDS seeds and both
    ! grids, on the GPU). Per seed and grid the counts are printed; pooled over the seeds, a grid's form is admitted
    ! when, for the pairs and for the particles, worse less better is at most twice the root of their sum plus one
    subroutine run_all_eul_prob_tab_screen_judged_tests
        type(judged_screen_counts)    :: c, tot
        character(len=:), allocatable :: msg, gname
        integer                       :: grid, seed, original
        logical                       :: l_pairs, l_ptcls
        write(*,'(a)') '**** running all eul_prob_tab_screen_judged tests ****'
        l_pairs = fftw_available()
        l_ptcls = mlx_metal_is_available()
        if( .not. (l_pairs .and. l_ptcls) )then
            write(*,'(a)') 'SKIP: the screen''s judged fills need FFTW and the GPU'
            return
        endif
        original = mlx_default_device()
        call mlx_set_default_device(MLX_DEVICES%gpu)
        do grid = JUDGED_SCREEN_WINDOW, JUDGED_SCREEN_DISK
            gname = merge('window', 'disk  ', grid == JUDGED_SCREEN_WINDOW)
            gname = trim(gname)
            tot   = judged_screen_counts()
            do seed = 1, JUDGED_NSEEDS
                call judged_screen(seed, grid, c, msg)
                call assert_int(0, len(msg), 'the judged fills of the '//gname//' run on seed '//itoa(seed)//': '//msg)
                if( len(msg) > 0 ) cycle
                call print_counts('seed '//itoa(seed), c)
                tot%nptcls     = tot%nptcls + c%nptcls
                tot%npairs     = tot%npairs + c%npairs
                tot%worse      = tot%worse + c%worse
                tot%better     = tot%better + c%better
                tot%lower      = tot%lower + c%lower
                tot%higher     = tot%higher + c%higher
                tot%same_pool  = tot%same_pool + c%same_pool
                tot%nmaps      = tot%nmaps + c%nmaps
                tot%nsrch      = tot%nsrch + c%nsrch
                tot%nwidths    = tot%nwidths + c%nwidths
                tot%width_diff = tot%width_diff + c%width_diff
                tot%width_maps = tot%width_maps + c%width_maps
            end do
            call print_counts('pooled', tot)
            l_pairs = real(tot%worse - tot%better, real64) <= 2._real64 * sqrt(real(tot%worse + tot%better, real64)) + &
                &1._real64
            l_ptcls = real(tot%lower - tot%higher, real64) <= 2._real64 * sqrt(real(tot%lower + tot%higher, real64)) + &
                &1._real64
            write(*,'(a,2(i0,a,f8.2,a),a)') '    screen judged '//gname//' verdict: pairs worse less better ', &
                &tot%worse - tot%better, ' against ', 2._real64 * sqrt(real(tot%worse + tot%better, real64)) + 1._real64, &
                &'; particles lower less higher ', tot%lower - tot%higher, ' against ', &
                &2._real64 * sqrt(real(tot%lower + tot%higher, real64)) + 1._real64, '; ', &
                &merge('admitted    ', 'not admitted', l_pairs .and. l_ptcls)
            call assert_true(tot%npairs > 0 .and. tot%nsrch(1) == tot%nsrch(2), 'the '//gname//'''s two fills refine '// &
                &'the same number of pairs, some under both')
            call assert_true(l_pairs .and. l_ptcls, 'the rows of shifted particles are admitted on the '//gname// &
                &': for the pairs and for the particles, worse less better is at most twice the root of their sum plus one')
        end do
        call mlx_set_default_device(original)

      contains

        subroutine print_counts( tag, k )
            character(len=*),           intent(in) :: tag
            type(judged_screen_counts), intent(in) :: k
            write(*,'(a,i0,a,11(i0,a),2es11.4)') '    screen judged '//gname//' '//tag// &
                &': particles ', k%nptcls, ', pairs refined under both ', k%npairs, ', worse ', k%worse, ', better ', &
                &k%better, '; particles lower ', k%lower, ', higher ', k%higher, '; same pool ', k%same_pool, &
                &'; maps (SIMPLE''s, rows) ', k%nmaps(1), ', ', k%nmaps(2), '; searches ', k%nsrch(1), ', ', k%nsrch(2), &
                &'; widths under both ', k%nwidths, ': mean difference and SIMPLE''s mean (px) ', k%width_diff / &
                &real(max(1, k%nwidths), real64), k%width_maps / real(max(1, k%nwidths), real64)
        end subroutine print_counts

    end subroutine run_all_eul_prob_tab_screen_judged_tests

    ! the device's checks with one form of the tail, and their count
    subroutine run_device_tests( dev, form )
        integer, intent(in) :: dev, form
        integer :: n0
        n0 = tests_run
        call test_fill_order_and_draws(dev, form)
        call test_blocks_slots_range(dev, form)
        call test_coarse_maps(dev, form)
        call test_refusals(dev, form)
        write(*,'(a,i0,a)') '    ', tests_run - n0, ' checks of the device'
    end subroutine run_device_tests

    ! SIMPLE's map path against a brute-force replay of its rules, on the seeded host fixture with the MLX backend's
    ! maps on device dev and the searches on a host calculator. Per particle: the pool (every distance at the origin
    ! selected in turn, the quantile summed in full), the screen (each pooled pair's map alone, the running cutoff
    ! handed to the calculator), the references refined (the projs_ns smallest losses), and the row's update replayed
    ! on searches of the replay's own from the same cells: the row is the replay's bit for bit, it changes exactly
    ! where the rule replaces an entry, and every refined entry is the replay's. Layout 3 screens by the rows of
    ! shifted particles, a block a call: the same pools, each pair's rows alone give the block's mode, and its shift
    ! is the one the calculator reports in the reference's axes. Layout 4 refines by the patches of shifted
    ! references besides, a block's searches a batch: each search alone in a batch gives the block's answer
    subroutine test_map_path( dev, seed, layout )
        integer, intent(in) :: dev, seed, layout
        type(polarft_host_fixture)     :: hf
        type(polarft_calc), target     :: pdev, phost
        type(polarft_calc), pointer    :: pf, pm
        type(parameters)               :: params_f
        type(eul_prob_tab)             :: tab, tab0
        type(pftc_shsrch_grad)         :: srch(2)
        type(prob_screen)              :: scr
        type(polar_cell_batch)         :: one
        type(prob_dense_entry)         :: row(PH_NREFS), row0(PH_NREFS), rowe(PH_NREFS)
        type(prob_refined_entry)       :: refd(MP_PROJS_NS), expd(MP_PROJS_NS)
        type(parameters)               :: params, params_h
        character(len=:), allocatable  :: msg, label
        real(real64)                   :: w(PH_NREFS), tot, acc, prior_w, prior_w_map, temp_i, temp_s, step(2)
        real(real32)                   :: shsig(PH_NPTCLS), pdist(PH_NREFS), eloss(PH_NREFS), best(MP_PROJS_NS)
        real(real32)                   :: loss1(1), sd1(1), cxy(3), dist, radius, lims(2, 2), tphys, xy(2)
        integer                        :: order(PH_NREFS), ebest(MP_PROJS_NS), eirot(PH_NREFS), irot1(1), irho1(1)
        integer                        :: ialpha1(1), i, k, r, m, ri, npool, nbest, im, kscreen, irot, n0, nref, nexp
        integer                        :: nbad(6), nchanged, nrefined, nflag
        real(real64)                   :: derr
        real(real64),     allocatable  :: xy1(:,:)
        real(real32),     allocatable  :: hd(:,:)
        integer,          allocatable  :: hi(:,:), ho(:)
        logical                        :: used(PH_NREFS), l_disk, l_ref
        label = 'map path L'//itoa(layout)//' '//device_name(dev)//' seed '//itoa(seed)
        write(*,'(a)') 'test_map_path '//label
        hf     = make_polarft_host_fixture(seed)
        params = parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=MP_NTHR, l_mlx=.true., shift_sigma=MP_SHIFT_SIGMA, &
            &trs=MP_TRS)
        params_h       = params
        params_h%l_mlx = .false.
        call polarft_host_calc(hf, params, pdev, msg, grad=layout == 4)
        call assert_int(0, len(msg), label//': the device calculator is made: '//msg)
        call polarft_host_calc(hf, params_h, phost, msg, grad=.true.)
        call assert_int(0, len(msg), label//': the host calculator of the searches is made: '//msg)
        do i = 1, PH_NPTCLS
            shsig(i) = MP_SHSIG(1 + mod(i, size(MP_SHSIG)))
        end do
        ! the layout: L0 the rows and maps on the host, L1 the rows on the device and the maps on the host, L2 both on
        ! the device, L3 the device's rows of shifted particles for the screen, L4 that screen and the searches by the
        ! device's patches of shifted references; the searches on the host in every other layout
        pf       => pdev
        pm       => pdev
        params_f =  params
        if( layout < 2 ) pm => phost
        if( layout == 0 )then
            pf       => phost
            params_f =  params_h
        endif
        ! the dense fill alone, and the fill with the map path
        call tab0%new_pipeline(params_f, pf, [(i, i = 1, PH_NPTCLS)])
        call tab0%set_draw_keys(seed, hf%ref_full)
        call tab0%set_temps(hf%temps)
        call tab0%fill_tab_range(1, PH_NPTCLS)
        call assert_int(0, len(tab0%message()), label//': the dense fill runs: '//tab0%message())
        call tab%new_pipeline(params_f, pf, [(i, i = 1, PH_NPTCLS)])
        call tab%set_draw_keys(seed, hf%ref_full)
        call tab%set_temps(hf%temps)
        call tab%set_iteration_model(MP_PROJS_NS, 0._real32)
        call tab%set_map_path(shsig, phost, host_maps=layout == 1)
        if( layout >= 3 ) call tab%set_screen_rows(.true., .true.)
        if( layout == 4 ) call tab%set_search_rows(.true., .true.)
        call tab%fill_tab_range(1, PH_NPTCLS)
        call assert_int(0, len(tab%message()), label//': the fill with the map path runs: '//tab%message())
        if( len(tab%message()) > 0 .or. len(tab0%message()) > 0 ) return
        ! the replay's maps (SIMPLE's set-up again; the rows of shifted particles under layout 3), steps and searches
        if( layout >= 3 ) call pm%set_shiftmap_form(POLARFT_MAP_FORMS%rows)
        radius = min(3._real32 * MP_SHIFT_SIGMA, 0.5_real32 * real(2 * PH_PFTSZ, real32) - 1._real32)
        call pm%setup_shiftmaps(real(MP_SHIFT_SIGMA, real64), real(radius, real64), real(MP_TRS, real64), prior_w, &
            &kscreen)
        step(1) = norm2(pm%shiftmap_shift(SHIFTMAP_SCREEN, 2, 1) - pm%shiftmap_shift(SHIFTMAP_SCREEN, 1, 1))
        step(2) = norm2(pm%shiftmap_shift(SHIFTMAP_WINDOW, 2, 1) - pm%shiftmap_shift(SHIFTMAP_WINDOW, 1, 1))
        lims(:, 1) = -radius
        lims(:, 2) =  radius
        call srch(1)%new_alternating(phost, lims, maxits=POLAR_CONT_MAXITS)
        lims(:, 1) = -MP_TRS
        lims(:, 2) =  MP_TRS
        call srch(2)%new_alternating(phost, lims, maxits=POLAR_CONT_MAXITS)
        if( layout == 4 )then
            ! the replay's searches are the device's patches, a search a batch
            call srch(2)%kill()
            call srch(2)%new_alternating(pdev, lims, maxits=POLAR_CONT_MAXITS)
            lims(:, 1) = -radius
            lims(:, 2) =  radius
            call srch(1)%kill()
            call srch(1)%new_alternating(pdev, lims, maxits=POLAR_CONT_MAXITS)
        endif
        nbad     = 0
        derr     = 0._real64
        nchanged = 0
        nrefined = 0
        nflag    = 0
        do i = 1, PH_NPTCLS
            call tab0%get_row(i, row0, refd, n0)
            call tab%get_row(i, row, refd, nref)
            call tab%batch_screen(i, scr)
            ! the pool: every distance at the origin selected in turn, the lower reference first among equals
            used = .false.
            do k = 1, PH_NREFS
                m = 0
                do r = 1, PH_NREFS
                    if( used(r) ) cycle
                    if( m == 0 )then
                        m = r
                    else if( row0(r)%dist < row0(m)%dist )then
                        m = r
                    endif
                end do
                order(k) = m
                used(m)  = .true.
                pdist(k) = row0(m)%dist
            end do
            temp_i = real(hf%temps(i), real64)
            do k = 1, PH_NREFS
                w(k) = exp(-max(0._real64, temp_i) * real(pdist(k) - pdist(1), real64))
            end do
            tot   = sum(w)
            npool = PH_NREFS
            acc   = 0._real64
            do k = 1, PH_NREFS
                acc = acc + w(k)
                if( acc >= 0.99_real64 * tot )then
                    npool = k
                    exit
                endif
            end do
            npool = min(PH_NREFS, max(2 * MP_PROJS_NS, npool))
            if( scr%npool /= npool )then
                nbad(1) = nbad(1) + 1
                cycle
            endif
            if( any(scr%pool /= order(1:npool)) ) nbad(1) = nbad(1) + 1
            ! the screen: each pooled pair's map alone, the running cutoff of the projs_ns best losses so far
            l_disk = shsig(i) < 0._real32 .or. 3._real32 * shsig(i) > MP_TRS
            if( l_disk .neqv. scr%l_disk ) nbad(2) = nbad(2) + 1
            im          = merge(SHIFTMAP_SCREEN, SHIFTMAP_WINDOW, l_disk)
            prior_w_map = 0._real64
            if( l_disk .and. shsig(i) < 0._real32 ) prior_w_map = prior_w
            ! the tempered temperature over the screen's band: the physical one in single precision, times prob_beta
            temp_s = params%prob_beta * real(real(acos(-1._real64) * pm%wsqsum_ptcl_band(i, kscreen) / &
                &(2._real64 * real(PH_PFTSZ, real64)), real32), real64)
            ! the rules are judged on the screen's own losses: the running cutoff keeps a width exactly where the loss
            ! is at most the worst of the projs_ns best so far; each pair's map alone gives the same mode and shift and
            ! the same loss and width, bit for bit from the host's maps and within the maps' cap from the device's on
            ! either device: MLX's CPU device gave the pool's bits on Apple silicon, not on x86-64 (2.2e-7 relative)
            best   = huge(1._real32)
            eloss  = huge(1._real32)
            eirot  = 0
            do k = 1, npool
                ri = order(k)
                l_ref = .not. scr%loss(ri) > maxval(best)
                if( l_ref .neqv. scr%sdev(ri) >= 0._real32 ) nbad(2) = nbad(2) + 1
                if( .not. l_ref .and. .not. bits_equal(scr%sdev(ri), -1._real32) ) nbad(2) = nbad(2) + 1
                call pm%gen_shiftmap(im, [ri], [i])
                call pm%shiftmap_mode(im, [temp_s], prior_w_map, irot1, irho1, ialpha1, loss1, &
                    &temp_phys=[temp_s / params%prob_beta], sdev=sd1, width_cutoff=[maxval(best)])
                xy = real(pm%shiftmap_shift(im, irho1(1), ialpha1(1)), real32)
                if( layout >= 3 )then
                    ! the rows' mode is the particle's shift: the reference's axes are the calculator's to report
                    call pm%shiftmap_shifts(xy1)
                    xy = real(xy1(:, 1), real32)
                endif
                if( irot1(1) /= scr%irot(ri) .or. .not. all(bits_equal(xy, scr%xy(:, ri))) ) nbad(2) = nbad(2) + 1
                derr = nan_max(derr, abs(real(loss1(1), real64) - real(scr%loss(ri), real64)) / &
                    &max(1._real64, abs(real(scr%loss(ri), real64))))
                derr = nan_max(derr, abs(real(sd1(1), real64) - real(scr%sdev(ri), real64)) / &
                    &max(1._real64, abs(real(scr%sdev(ri), real64))))
                if( layout < 2 .and. .not. (bits_equal(loss1(1), scr%loss(ri)) .and. bits_equal(sd1(1), &
                    &scr%sdev(ri))) ) nbad(2) = nbad(2) + 1
                if( scr%loss(ri) < maxval(best) ) best(maxloc(best, dim=1)) = scr%loss(ri)
                eloss(ri) = scr%loss(ri)
                eirot(ri) = scr%irot(ri)
            end do
            ! the references refined: the projs_ns smallest losses selected in turn
            nbest = min(MP_PROJS_NS, npool)
            used  = .false.
            do k = 1, nbest
                m = 0
                do r = 1, PH_NREFS
                    if( used(r) ) cycle
                    if( m == 0 )then
                        m = r
                    else if( eloss(r) < eloss(m) )then
                        m = r
                    endif
                end do
                ebest(k) = m
                used(m)  = .true.
            end do
            if( scr%nbest /= nbest )then
                nbad(3) = nbad(3) + 1
            else if( any(scr%best /= ebest(1:nbest)) )then
                nbad(3) = nbad(3) + 1
            endif
            ! the row's update replayed: the searches from the cells, an entry replaced when the refinement beat the
            ! stored shift or its distance beats the entry
            rowe  = row0
            nexp  = 0
            tphys = real(real(hf%temps(i), real64) / params%prob_beta, real32)
            do k = 1, nbest
                ri = ebest(k)
                if( eloss(ri) >= huge(1._real32) / 2._real32 ) cycle
                m    = merge(1, 2, l_disk)
                irot = eirot(ri)
                call srch(m)%set_indices(ri, i)
                if( layout == 4 )then
                    one%iptcl = [i]
                    one%iref  = [ri]
                    one%xy    = scr%xy(:, ri:ri)
                    one%step  = real(step(m), real32)
                    one%disk  = merge(radius, 0._real32, l_disk)
                    if( allocated(one%origin_corr) ) deallocate(one%origin_corr)
                    call srch(m)%minimize_in_cell_batch(one)
                    irot  = one%irot_out(1)
                    cxy   = one%cxy(:, 1)
                    l_ref = one%refined(1)
                else if( l_disk )then
                    call srch(m)%minimize_in_cell(irot, scr%xy(:, ri), real(step(1), real32), cxy, l_ref, &
                        &disk_radius=radius)
                else
                    call srch(m)%minimize_in_cell(irot, scr%xy(:, ri), real(step(2), real32), cxy, l_ref)
                endif
                if( l_ref ) nflag = nflag + 1
                dist = huge(1._real32)
                if( .not. cxy(1) < 1.e-10_real32 ) dist = -log(cxy(1))
                if( .not. l_ref .and. .not. dist < rowe(ri)%dist ) cycle
                rowe(ri)   = prob_dense_entry(dist, irot)
                nexp       = nexp + 1
                ! the pose's loss: the map's prior on the increment at the physical temperature, when it is positive
                expd(nexp) = prob_refined_entry(i, ri, cxy(2), cxy(3), dist, scr%sdev(ri))
                if( tphys > 0._real32 ) expd(nexp)%loss = dist + real(prior_w * sum(real(cxy(2:3), real64)**2) / &
                    &real(tphys, real64), real32)
            end do
            if( .not. (all(bits_equal(row%dist, rowe%dist)) .and. all(row%inpl == rowe%inpl)) ) nbad(4) = nbad(4) + 1
            ! the row changes exactly where the rule replaced an entry
            do r = 1, PH_NREFS
                if( bits_equal(row(r)%dist, row0(r)%dist) .and. row(r)%inpl == row0(r)%inpl ) cycle
                nchanged = nchanged + 1
                if( .not. any(expd(1:nexp)%ri == r) ) nbad(5) = nbad(5) + 1
            end do
            if( nref /= nexp )then
                nbad(6) = nbad(6) + 1
            else
                do k = 1, nref
                    if( .not. (refd(k)%i == expd(k)%i .and. refd(k)%ri == expd(k)%ri .and. bits_equal(refd(k)%x, &
                        &expd(k)%x) .and. bits_equal(refd(k)%y, expd(k)%y) .and. bits_equal(refd(k)%loss, expd(k)%loss) &
                        &.and. bits_equal(refd(k)%sdev, expd(k)%sdev)) )then
                        nbad(6) = nbad(6) + 1
                    endif
                end do
            endif
            nrefined = nrefined + nexp
        end do
        write(*,'(a,i0,a,i0,a,i0,a,es10.3)') '    '//label//': ', nrefined, ' entries refined (', nflag, &
            &' searches beat the stored shift), ', nchanged, ' row entries changed; a pair''s map alone against '// &
            &'the pool''s: largest relative difference ', derr
        call assert_true(derr <= POLAR_MAP_CAP_L2, label//': each pooled pair''s map alone gives the screen''s loss '// &
            &'and width within the maps'' cap')
        call assert_int(0, nbad(1), label//': every pool is the brute force''s: the leading quantile of the origin''s '// &
            &'posterior, twice projs_ns at least, in the order of the origin''s distances')
        call assert_int(0, nbad(2), label//': every screen is the brute force''s: the disk or the window, each pooled '// &
            &'pair''s mode and shift as its map alone gives them, its width where the running cutoff keeps it and none '// &
            &'elsewhere')
        call assert_int(0, nbad(3), label//': the references refined are the projs_ns smallest screen losses')
        call assert_int(0, nbad(4), label//': every row is the replay''s rule applied to the dense row, bit for bit')
        call assert_int(0, nbad(5), label//': a row changes exactly where the rule replaces an entry')
        call assert_int(0, nbad(6), label//': every refined entry is the replay''s: reference, shift, the pose''s '// &
            &'loss and the screen''s width')
        ! deferred, the screens and the refinements called apart (the workflow's stages) give the fill's bits
        call tab0%kill()
        call tab0%new_pipeline(params_f, pf, [(i, i = 1, PH_NPTCLS)])
        call tab0%set_draw_keys(seed, hf%ref_full)
        call tab0%set_temps(hf%temps)
        call tab0%set_iteration_model(MP_PROJS_NS, 0._real32)
        call tab0%set_map_path(shsig, phost, host_maps=layout == 1, deferred=.true.)
        if( layout >= 3 ) call tab0%set_screen_rows(.true., .true.)
        if( layout == 4 ) call tab0%set_search_rows(.true., .true.)
        call tab0%fill_tab_range(1, PH_NPTCLS)
        call tab0%screen_batch()
        call tab0%refine_batch()
        call assert_int(0, len(tab0%message()), label//': the deferred map path runs: '//tab0%message())
        nbad = 0
        do i = 1, PH_NPTCLS
            call tab%get_row(i, row, refd, nref)
            call tab0%get_row(i, rowe, expd, nexp)
            if( .not. (all(bits_equal(row%dist, rowe%dist)) .and. all(row%inpl == rowe%inpl) .and. nref == nexp) ) &
                &nbad(1) = nbad(1) + 1
        end do
        call assert_int(0, nbad(1), label//': the map path deferred to the workflow''s stages gives the fill''s rows '// &
            &'bit for bit')
        ! rows handed over (batch_entries) before the refinement: the refinement and a screen are refused, not run on
        ! rows the driver no longer holds, and kill closes the path
        call tab0%fill_tab_range(1, PH_NPTCLS)
        call tab0%screen_batch()
        call tab0%batch_entries(hd, hi, ho)
        call tab0%refine_batch()
        call assert_true(index(tab0%message(), 'handed over') > 0, label//': the refinement is refused after the rows '// &
            &'were handed over: '//tab0%message())
        call tab0%screen_batch()
        call assert_true(index(tab0%message(), 'handed over') > 0, label//': a screen is refused after the rows were '// &
            &'handed over: '//tab0%message())
        ! the refusals: a device calculator for the searches; the map path without an iteration model
        call tab0%set_map_path(shsig, pdev)
        call assert_true(index(tab0%message(), 'host calculator') > 0, label//': the searches are refused a device '// &
            &'calculator: '//tab0%message())
        call tab0%kill()
        call tab0%new_pipeline(params, pdev, [(i, i = 1, PH_NPTCLS)])
        call tab0%set_draw_keys(seed, hf%ref_full)
        call tab0%set_temps(hf%temps)
        call tab0%set_map_path(shsig, phost)
        call tab0%fill_tab_range(1, PH_NPTCLS)
        call assert_true(index(tab0%message(), 'no iteration model') > 0, label//': the map path is refused without '// &
            &'an iteration model: '//tab0%message())
        ! a host calculator of the searches without its continuous evaluators, or sized for a smaller team: refused
        ! before any search, where the scans would score NaN
        call phost%kill()
        call polarft_host_calc(hf, params_h, phost, msg)
        call map_path_refusal(phost, 'continuous evaluators', 'without its continuous evaluators')
        call phost%kill()
        params_h%nthr = 1
        call polarft_host_calc(hf, params_h, phost, msg, grad=.true.)
        call map_path_refusal(phost, 'smaller team', 'sized for a smaller team than the fill''s')
        ! the device's forms of the screen and of the searches are refused a fill on the host backend
        if( layout == 0 )then
            call tab%set_screen_rows(.true., .false.)
            call assert_true(index(tab%message(), 'MLX backend') > 0, label//': the rows of shifted particles are '// &
                &'refused a host fill: '//tab%message())
            call tab%set_search_rows(.false., .true.)
            call assert_true(index(tab%message(), 'MLX backend') > 0, label//': the patch of shifted references is '// &
                &'refused a host fill: '//tab%message())
        endif
        call srch(1)%kill()
        call srch(2)%kill()
        call tab%kill()
        call tab0%kill()
        call pdev%kill()
        call phost%kill()

      contains

        ! a fill with the map path on the host calculator pc is refused, its message holding key
        subroutine map_path_refusal( pc, key, what )
            type(polarft_calc), target, intent(inout) :: pc
            character(len=*),           intent(in)    :: key, what
            call tab0%new_pipeline(params, pdev, [(i, i = 1, PH_NPTCLS)])
            call tab0%set_draw_keys(seed, hf%ref_full)
            call tab0%set_temps(hf%temps)
            call tab0%set_iteration_model(MP_PROJS_NS, 0._real32)
            call tab0%set_map_path(shsig, pc)
            call tab0%fill_tab_range(1, PH_NPTCLS)
            call assert_true(index(tab0%message(), key) > 0, label//': the map path is refused a host calculator '// &
                &what//': '//tab0%message())
            call tab0%kill()
        end subroutine map_path_refusal

    end subroutine test_map_path

    ! an integer as text
    function itoa( n ) result(s)
        integer, intent(in) :: n
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') n
        s = trim(b)
    end function itoa

    ! ---- the fixture -------------------------------------------------------------------------------------

    ! the half of a particle: half 1 (SIMPLE's even half) holds the odd indices
    pure integer function half_of( i )
        integer, intent(in) :: i
        half_of = 2 - mod(i, 2)
    end function half_of

    ! a reference ring at ring position m (0-based) of shell k, reference j, half h, in real64
    pure complex(real64) function ring_value( m, k, j, h )
        integer, intent(in) :: m, k, j, h
        real(real64) :: theta, phi
        theta = 2._real64 * acos(-1._real64) * real(m, real64) / real(NROT, real64)
        phi   = real(2 * j + h, real64) / 7._real64 + real(k, real64) / 11._real64
        ring_value = cmplx(1._real64 + .03_real64 * k + .07_real64 * j + .11_real64 * h + &
            &.21_real64 * cos(2._real64 * theta + phi) + .13_real64 * cos(4._real64 * theta - phi), &
            &.31_real64 * sin(theta + phi) + .17_real64 * cos(3._real64 * theta - phi), real64)
    end function ring_value

    ! the shift of cell (irho, ialpha) of the window's grid, reference frame
    pure function grid_shift( irho, ialpha ) result(s)
        integer, intent(in) :: irho, ialpha
        real(real64) :: s(2), alpha
        alpha = 2._real64 * acos(-1._real64) * real(ialpha - 1, real64) / real(NALPHA, real64)
        s     = real(irho - 1, real64) * RHO_STEP * [cos(alpha), sin(alpha)]
    end function grid_shift

    ! the full ring rfull of shell k at rotation offset r (0-based), shifted by s in its own frame
    function posed( rfull, k, r, s ) result(p)
        complex(real64), intent(in) :: rfull(:)
        integer,         intent(in) :: k, r
        real(real64),    intent(in) :: s(2)
        complex(real64) :: p(size(rfull))
        real(real64)    :: theta, ax, ay
        integer         :: m, q
        do m = 0, NROT - 1
            q     = modulo(m - r, NROT)
            theta = 2._real64 * acos(-1._real64) * real(q, real64) / real(NROT, real64)
            ax    = 2._real64 * acos(-1._real64) * real(k, real64) * sin(theta) / real(BOX, real64)
            ay    = -2._real64 * acos(-1._real64) * real(k, real64) * cos(theta) / real(BOX, real64)
            p(m + 1) = rfull(q + 1) * exp(cmplx(0._real64, ax * s(1) + ay * s(2), real64))
        end do
    end function posed

    ! particles 1 and 2 are unshifted; the others sit on the second and third radii of the window's grid
    function make_fixture() result(fx)
        type(tab_fixture) :: fx
        complex(real64)   :: p(NROT)
        real(real64)      :: theta
        integer           :: h, j, k, m, i
        do k = 1, NK
            fx%w(k, 1) = real(k, real64) / (.5_real64 + .1_real64 * k)
            fx%w(k, 2) = real(k, real64) / (.8_real64 + .05_real64 * k)
        end do
        do h = 1, 2
            do j = 1, NREF
                do k = 1, NK
                    do m = 0, PFTSZ - 1
                        fx%rref(m + 1, k, j, h) = cmplx(ring_value(m, k, j, h), kind=real32)
                    end do
                end do
            end do
        end do
        do i = 1, NPTCL
            h            = half_of(i)
            fx%src(i)    = 1 + mod(2 * i, NREF)
            fx%rot(i)    = mod(5 * i, NROT)
            fx%irho(i)   = 1 + (i - 1) / 2
            fx%ialpha(i) = 1 + mod(3 * i, NALPHA)
            do k = 1, NK
                p = posed(polar_full_ring(cmplx(fx%rref(:, k, fx%src(i), h), kind=real64)), k, fx%rot(i), &
                    &grid_shift(fx%irho(i), fx%ialpha(i)))
                do m = 0, PFTSZ - 1
                    theta = 2._real64 * acos(-1._real64) * real(m, real64) / real(NROT, real64)
                    fx%ctf(m + 1, k, i) = real(.6_real64 + .2_real64 * cos(2._real64 * theta + .3_real64 * i) + &
                        &.1_real64 * sin(.2_real64 * k), real32)
                    fx%x(m + 1, k, i)   = cmplx(real(fx%ctf(m + 1, k, i), real64) * p(m + 1), kind=real32)
                end do
            end do
        end do
    end function make_fixture

    ! the normalised residual of particle i against reference j of its half at rotation ir (1-based) and cell
    ! (irho, ialpha), over the shells 1..KSCREEN: sum w |X - C R_pose|^2 / sum w |X|^2 on the full ring, real64
    function oracle_cell( fx, i, j, pose ) result(loss)
        type(tab_fixture), intent(in) :: fx
        integer,           intent(in) :: i, j, pose(3)
        real(real64)    :: loss, num, den
        complex(real64) :: xf(NROT), cf(NROT), shifted(NROT)
        integer         :: k, h
        h   = half_of(i)
        num = 0._real64
        den = 0._real64
        do k = 1, KSCREEN
            xf = polar_full_ring(cmplx(fx%x(:, k, i), kind=real64))
            cf = cmplx(real([fx%ctf(:, k, i), fx%ctf(:, k, i)], real64), 0._real64, real64)
            shifted = posed(polar_full_ring(cmplx(fx%rref(:, k, j, h), kind=real64)), k, pose(1) - 1, &
                &grid_shift(pose(2), pose(3)))
            num = num + fx%w(k, h) * sum(abs(xf - cf * shifted)**2)
            den = den + fx%w(k, h) * sum(abs(xf)**2)
        end do
        loss = num / den
    end function oracle_cell

    ! ---- the calculator and the driver ---------------------------------------------------------------------

    function fixture_params() result(params)
        type(parameters) :: params
        params%pftsz       = PFTSZ
        params%box         = BOX
        params%nthr        = 2
        params%shift_sigma = SHIFT_SIGMA
        params%smpd        = 1._real32
        params%trs         = TRS
    end function fixture_params

    ! 1 when the calculator refused its last call, else 0
    integer function refused( pftc )
        type(polarft_calc), intent(in) :: pftc
        refused = merge(1, 0, len(pftc%message()) > 0)
    end function refused

    ! the fixture's calculator: both halves' references and every particle, set and memoized; nbad counts the
    ! calls that were refused
    subroutine feed_calc( pftc, fx, nbad )
        type(polarft_calc), intent(inout) :: pftc
        type(tab_fixture),  intent(in)    :: fx
        integer,            intent(out)   :: nbad
        integer :: h, j, i
        call pftc%new(fixture_params(), NREF, [1, NPTCL], [1, NK])
        nbad = refused(pftc)
        call pftc%set_sigma2_weights(fx%w)
        nbad = nbad + refused(pftc)
        call pftc%set_tile_plan(2, 3)
        nbad = nbad + refused(pftc)
        call pftc%set_tail_form(fx%tail)
        nbad = nbad + refused(pftc)
        do h = 1, 2
            do j = 1, NREF
                call pftc%set_ref_pft(j, cmplx(fx%rref(:, :, j, h), kind=real64), h == 1)
                nbad = nbad + refused(pftc)
            end do
        end do
        do i = 1, NPTCL
            call pftc%set_eo(i, half_of(i) == 1)
            nbad = nbad + refused(pftc)
            call pftc%set_ptcl_ctfmat(i, fx%ctf(:, :, i))
            nbad = nbad + refused(pftc)
            call pftc%set_ptcl_pft(i, fx%x(:, :, i))
            nbad = nbad + refused(pftc)
        end do
        call pftc%memoize_refs
        nbad = nbad + refused(pftc)
        call pftc%memoize_ptcls
        nbad = nbad + refused(pftc)
    end subroutine feed_calc

    ! a driver of every particle of the calculator, with its keys and sharp temperatures; nbad counts the calls
    ! that were refused
    subroutine make_driver( tab, pftc, nbad )
        type(eul_prob_tab), intent(inout) :: tab
        type(polarft_calc), intent(inout) :: pftc
        integer,            intent(out)   :: nbad
        real(real32) :: temps(NPTCL)
        integer      :: i
        temps = TEMP_SHARP
        call tab%new_pipeline(fixture_params(), pftc, [(i, i = 1, NPTCL)])
        nbad = merge(1, 0, len(tab%message()) > 0)
        call tab%set_draw_keys(SEED, [(i, i = 1, NREF)])
        nbad = nbad + merge(1, 0, len(tab%message()) > 0)
        call tab%set_temps(temps)
        nbad = nbad + merge(1, 0, len(tab%message()) > 0)
    end subroutine make_driver

    ! ---- the tests -----------------------------------------------------------------------------------------

    ! one fill of every particle: the batch comes back with the even half first; an unshifted particle's entry
    ! against its source reference is the known rotation; every entry is the calculator's own score of the same
    ! block with the oracle module's keyed variates, bit for bit; an entry's distance is its row's at its rotation
    subroutine test_fill_order_and_draws( dev , form )
        integer, intent(in) :: dev, form
        type(tab_fixture)         :: fx
        type(polarft_calc)        :: pftc
        type(eul_prob_tab)        :: tab
        real(real32), allocatable :: dists(:,:), rows(:,:,:), u(:,:), dref(:,:)
        integer,      allocatable :: irots(:,:), order(:), iref(:,:)
        real(real32)              :: temps(3)
        integer                   :: nbad, n, j, r, h, live0, nknown, nrow
        logical                   :: same
        write(*,'(a)') 'test_fill_order_and_draws'
        fx = make_fixture()
        fx%tail = form
        call feed_calc(pftc, fx, nbad)
        call assert_int(0, nbad, 'the calculator is set and memoized: '//pftc%message())
        call make_driver(tab, pftc, n)
        call assert_int(0, n, 'the driver is made, with its keys and temperatures: '//tab%message())
        call assert_true(pftc%ref_tiles_current(), 'the driver is made on the reference tiles memoize_refs made')
        live0 = mlx_live_count()
        call tab%set_fill_options(NPTCL, 1, .true., .false.)
        call tab%fill_tab_range(1, NPTCL)
        call assert_int(0, len(tab%message()), device_name(dev)//': the range is filled: '//tab%message())
        call tab%batch_entries(dists, irots, order)
        call tab%batch_full_rows(rows)
        if( .not. allocated(dists) .or. .not. allocated(rows) ) return
        call assert_true(all(order == [1, 3, 5, 2, 4, 6]), device_name(dev)//': the batch holds the even half''s '//&
            &'particles first, then the odd half''s, each in the order of pinds')
        call assert_true(all(shape(dists) == [NREF, NPTCL]) .and. all(shape(rows) == [NROT, NREF, NPTCL]), &
            &'the batch''s rows are (references, particles) and its full rows (rotations, references, particles)')
        nknown = 0
        nrow   = 0
        do j = 1, NPTCL
            if( fx%irho(order(j)) == 1 )then
                if( irots(fx%src(order(j)), j) == fx%rot(order(j)) + 1 ) nknown = nknown + 1
            endif
            do r = 1, NREF
                if( bits_equal(dists(r, j), rows(irots(r, j), r, j)) ) nrow = nrow + 1
            end do
        end do
        call assert_int(2, nknown, device_name(dev)//': an unshifted particle built from its reference rotated by '//&
            &'r steps has its entry at rotation r + 1')
        call assert_int(NREF * NPTCL, nrow, device_name(dev)//': an entry''s distance is its full row''s at its rotation')
        ! the calculator scoring each half's block itself, the variates from the oracle module's generator
        same  = .true.
        temps = TEMP_SHARP
        do h = 1, 2
            allocate(u(NREF, 3), dref(NREF, 3), iref(NREF, 3))
            do j = 1, 3
                do r = 1, NREF
                    u(r, j) = real(polar_keyed_u(SEED, order(3 * (h - 1) + j), r), real32)
                end do
            end do
            call pftc%set_block_variates(u)
            call pftc%score_block_posterior(3, order(3 * (h - 1) + 1:3 * h), NREF, [(r, r = 1, NREF)], temps, dref, iref)
            same = same .and. refused(pftc) == 0 .and. all(bits_equal(dref, dists(:, 3 * (h - 1) + 1:3 * h))) .and. &
                &all(iref == irots(:, 3 * (h - 1) + 1:3 * h))
            deallocate(dref, iref)
        end do
        call assert_true(same, device_name(dev)//': the fill''s entries are the calculator''s own for the same '//&
            &'blocks and keyed variates, bit for bit')
        call assert_true(all(tab%fill_seconds() >= 0._real64) .and. sum(tab%fill_seconds()) > 0._real64, &
            &'the fill records its host seconds')
        call tab%kill
        call tab%kill
        ! the fused form's workspaces keep the rows variant the first block with rows built
        call assert_int(live0 + merge(2, 0, form == POLARFT_TAILS%metal), mlx_live_count(), device_name(dev)//&
            &': the driver holds no array of its own')
        call pftc%kill
    end subroutine test_fill_order_and_draws

    ! blocks of one tile of particles with two in flight, and a part of the range, give the entries of one
    ! block per half, bit for bit: a particle keeps its place in its tile, which is what its entry depends on
    subroutine test_blocks_slots_range( dev , form )
        integer, intent(in) :: dev, form
        type(tab_fixture)         :: fx
        type(polarft_calc)        :: pftc
        type(eul_prob_tab)        :: tab
        real(real32), allocatable :: d0(:,:), d1(:,:)
        integer,      allocatable :: i0(:,:), i1(:,:), o0(:), o1(:)
        integer                   :: nbad, n, j, j0
        logical                   :: same
        write(*,'(a)') 'test_blocks_slots_range'
        fx = make_fixture()
        fx%tail = form
        call feed_calc(pftc, fx, nbad)
        call make_driver(tab, pftc, n)
        call assert_int(0, nbad + n, 'the calculator and the driver are made')
        call tab%set_fill_options(NPTCL, 1, .false., .false.)
        call tab%fill_tab_range(1, NPTCL)
        call tab%batch_entries(d0, i0, o0)
        call tab%set_fill_options(2, 2, .false., .false.)
        call tab%fill_tab_range(1, NPTCL)
        call assert_int(0, len(tab%message()), device_name(dev)//': blocks of two particles, two in flight, are filled')
        call tab%batch_entries(d1, i1, o1)
        if( .not. allocated(d0) .or. .not. allocated(d1) ) return
        call assert_true(all(o1 == o0) .and. all(bits_equal(d1, d0)) .and. all(i1 == i0), device_name(dev)//&
            &': blocks of two particles with two in flight give the entries of one block per half')
        call tab%set_fill_options(2, 1, .false., .false.)
        call tab%fill_tab_range(1, 4)
        call assert_int(0, len(tab%message()), device_name(dev)//': a part of the range is filled')
        call tab%batch_entries(d1, i1, o1)
        if( .not. allocated(d1) ) return
        call assert_true(all(o1 == [1, 3, 2, 4]), device_name(dev)//': a part of the range comes back in the '//&
            &'batch''s order')
        same = .true.
        do j = 1, size(o1)
            j0   = findloc(o0, o1(j), dim=1)
            same = same .and. all(bits_equal(d1(:, j), d0(:, j0))) .and. all(i1(:, j) == i0(:, j0))
        end do
        call assert_true(same, device_name(dev)//': a part of the range has the whole range''s entries')
        call pftc%kill
    end subroutine test_blocks_slots_range

    ! the fill sets the two coarse maps up by SIMPLE's rule and reads each particle's candidates on the window:
    ! the band ends at the rule's shell, every mode lies on the rule's grid, and its loss is the direct residual
    ! at that cell of that grid
    subroutine test_coarse_maps( dev , form )
        integer, intent(in) :: dev, form
        type(tab_fixture)         :: fx
        type(polarft_calc)        :: pftc
        type(eul_prob_tab)        :: tab
        type(polar_map_results)   :: res
        real(real32), allocatable :: dists(:,:)
        integer,      allocatable :: irots(:,:), order(:)
        real(real64)              :: worst, lo, sworst
        integer                   :: nbad, n, i, j, c, cands(NCAND, NPTCL)
        write(*,'(a)') 'test_coarse_maps'
        fx = make_fixture()
        fx%tail = form
        call feed_calc(pftc, fx, nbad)
        call make_driver(tab, pftc, n)
        call assert_int(0, nbad + n, 'the calculator and the driver are made')
        do i = 1, NPTCL
            cands(:, i) = [fx%src(i), 1 + mod(fx%src(i), NREF)]
        end do
        call tab%set_candidates(cands)
        call assert_int(0, len(tab%message()), 'the candidates are set: '//tab%message())
        call pftc%set_shiftmap_options(2, .false., .false., .false.)
        call tab%set_fill_options(3, 1, .false., .false.)
        call tab%fill_tab_range(1, NPTCL)
        call assert_int(0, len(tab%message()), device_name(dev)//': the dense rows and the maps are filled: '//&
            &tab%message())
        call assert_int(KSCREEN, pftc%shiftmap_kstop(SHIFTMAP_WINDOW), device_name(dev)//': the window''s band ends '//&
            &'at SIMPLE''s shell max(kfrom + 1, kto / 2)')
        call tab%batch_entries(dists, irots, order)
        call tab%batch_map_results(res)
        call assert_true(allocated(res%shifts), device_name(dev)//': the driver hands over the modes'' shifts')
        if( .not. allocated(res%loss) .or. .not. allocated(order) .or. .not. allocated(res%shifts) ) return
        call assert_true(all(shape(res%loss) == [NCAND, NPTCL]), 'the maps'' results are (candidates, particles)')
        call assert_true(all(res%irot >= 1 .and. res%irot <= NROT) .and. all(res%irho >= 1 .and. res%irho <= NRHO) &
            &.and. all(res%ialpha >= 1 .and. res%ialpha <= NALPHA), device_name(dev)//': every mode lies on the '//&
            &'grid of SIMPLE''s rule')
        call assert_true(all(res%sdev >= 0._real32), 'every pair has a width')
        worst  = 0._real64
        sworst = 0._real64
        do j = 1, NPTCL
            do c = 1, NCAND
                lo     = oracle_cell(fx, order(j), cands(c, order(j)), [res%irot(c, j), res%irho(c, j), res%ialpha(c, j)])
                worst  = nan_max(worst, abs(real(res%loss(c, j), real64) - lo) / max(1._real64, abs(lo)))
                sworst = nan_max(sworst, nan_maxval(abs(res%shifts(:, c, j) - grid_shift(res%irho(c, j), &
                    &res%ialpha(c, j)))))
            end do
        end do
        write(*,'(a,es10.3)') '    coarse maps: largest returned loss error at the returned cell ', worst
        call assert_true(sworst <= POLAR_MAP_SHIFT_TOL, device_name(dev)//': every mode''s shift is its cell''s in the '//&
            &'reference''s axes')
        call assert_true(worst <= POLAR_MAP_CAP_L2, device_name(dev)//': every returned loss is the direct residual '//&
            &'at the returned cell of the grid of SIMPLE''s rule')
        ! the maps alone: the same results without the dense stage
        call tab%set_fill_stages(.false., .true.)
        call tab%fill_tab_range(1, NPTCL)
        call tab%batch_entries(dists, irots, order)
        call assert_true(len(tab%message()) == 0 .and. .not. allocated(dists), device_name(dev)//': the maps'' '//&
            &'stage runs alone and leaves no dense rows')
        call pftc%kill
    end subroutine test_coarse_maps

    ! what the driver cannot carry out is refused with its reason, and the calculator's refusals come through
    subroutine test_refusals( dev , form )
        integer, intent(in) :: dev, form
        type(tab_fixture)  :: fx
        type(polarft_calc) :: pftc
        type(eul_prob_tab) :: tab
        real(real32)       :: temps(NPTCL)
        integer            :: nbad, i
        write(*,'(a)') 'test_refusals'
        fx    = make_fixture()
        fx%tail = form
        temps = TEMP_SHARP
        call tab%fill_tab_range(1, NPTCL)
        call assert_true(index(tab%message(), 'new_pipeline') > 0, device_name(dev)//': a driver that was not '//&
            &'made refuses a fill')
        call feed_calc(pftc, fx, nbad)
        call tab%new_pipeline(fixture_params(), pftc, [(i, i = 1, NPTCL)])
        call tab%fill_tab_range(1, NPTCL)
        call assert_true(index(tab%message(), 'set_temps') > 0, device_name(dev)//': a fill without temperatures '//&
            &'is refused')
        call tab%set_temps(temps)
        call tab%fill_tab_range(1, NPTCL)
        call assert_true(index(tab%message(), 'set_draw_keys') > 0, device_name(dev)//': a fill without the keys '//&
            &'of its draws is refused')
        call tab%set_draw_keys(SEED, [(i, i = 1, NREF)])
        call tab%fill_tab_range(0, NPTCL)
        call assert_true(index(tab%message(), 'range') > 0, device_name(dev)//': a range outside the particles '//&
            &'is refused')
        call tab%set_fill_stages(.false., .true.)
        call assert_true(index(tab%message(), 'set_candidates') > 0, device_name(dev)//': the maps'' stage without '//&
            &'candidates is refused')
        call tab%set_fill_stages(.false., .false.)
        call tab%fill_tab_range(1, NPTCL)
        call assert_true(index(tab%message(), 'no stage') > 0, device_name(dev)//': a fill without a stage is refused')
        call tab%set_fill_stages(.true., .false.)
        call tab%set_fill_options(0, 1, .false., .false.)
        call assert_true(index(tab%message(), 'block') > 0, device_name(dev)//': a block without a particle is refused')
        call tab%fill_tab_range(1, NPTCL)
        call assert_int(0, len(tab%message()), device_name(dev)//': after the refusals the range is filled')
        ! a particle the calculator does not hold: the calculator's refusal is the driver's
        call tab%new_pipeline(fixture_params(), pftc, [1, 3, NPTCL + 1])
        call tab%set_draw_keys(SEED, [(i, i = 1, NREF)])
        call tab%set_temps(temps(1:3))
        call tab%fill_tab_range(1, 3)
        call assert_true(index(tab%message(), 'particle index') > 0, device_name(dev)//': a particle the '//&
            &'calculator does not hold is refused by the calculator, and the driver says so')
        call tab%kill
        call pftc%kill
    end subroutine test_refusals

end module mlxf_toy_eul_prob_tab_tester
