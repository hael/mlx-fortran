!@descr: tests of the toy hybrid_cycle: the fixture's two forms of one image, planes from posed particles and the map's scale, every handoff of the chain by its edge, both routes against their plain composition, and the refusals
! The fixture (mlxf_oracle_hybrid_fixture) makes each particle once; its polar section is held to the image's direct
! transform (HYBRID_POLAR_ERR). With the true poses the PCG's maps are held to the phantom (HYBRID_MAP_RESID) and
! their amplitude over the phantom's is measured at two boxes (HYBRID_SCALE_SPREAD). The chain runs two connected
! iterations, the second on the first's maps, each route equal to its plain composition word for word. Its edges,
! checked by number: 1 maps to references, 2 references to matching, 3 one image to its two forms, 4 matching to the
! pose's start, 5 pose to the planes, 6 the planes' accumulators to the PCG, 7 the insertion's route, 8 the PCG's
! maps to the next iteration. Named-only: the larger boxes and the chain's teams.
module mlxf_toy_hybrid_cycle_tester
use, intrinsic :: iso_fortran_env, only: real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite
use omp_lib,                      only: omp_get_max_threads, omp_set_num_threads
use mlxf,                         only: mlx_peak_memory, mlx_reset_peak_memory, mlx_default_device, &
                                        mlx_set_default_device, MLX_DEVICES
use mlxf_test_defs,               only: WORKFLOW_PCG_MSKRAD_FRAC, CARTFT_NOT_ATTEMPTED, HYBRID_TINY, HYBRID_PCG_ITERS, &
                                        PROJ_FORMS, CARTFT_FORMS, HYBRID_POLAR_ERR, HYBRID_MAP_RESID, &
                                        HYBRID_SCALE_SPREAD, PCG_LAMBDA, RECON_PCG_TOLERANCES, FFTW_MISSING, &
                                        hybrid_fixture_spec, hybrid_fixture, hybrid_cycle_spec, parameters, ori, &
                                        fplane_type
use mlxf_test_fftw,               only: fftw_available
use mlxf_toy_reconstructor,       only: reconstructor
use mlxf_toy_pcg_solver,          only: pcg_solver_outcome
use mlxf_toy_hybrid_cycle,        only: hybrid_cycle, pack_raw_accum
use mlxf_toy_projector_workspace, only: gather_kernel_builds
use mlxf_toy_cartft_workspace,    only: cartft_kernel_source_available
use mlxf_oracle_hybrid_fixture,   only: hybrid_fixture_make, hybrid_fixture_polar_error, hybrid_fixture_map_terms
use mlxf_test_utils,              only: assert_true, bits_equal, test_devices
use mlxf_test_reduce,             only: nan_max, nan_maxval
implicit none
private
public :: run_all_hybrid_cycle_tests, run_all_hybrid_cycle_checks_tests

real(real64), parameter :: PI            = acos(-1._real64)
! the chain's teams (one process of 30 threads and of 8) and the fixture of their check
integer,      parameter :: TEAMS(2)      = [30, 8]
integer,      parameter :: TEAM_BOX      = 32
integer,      parameter :: TEAM_NPTCLS   = 256
! the boxes of the polar sections' check (one particle of each half; pftsz the box, shells 2 .. box/2 - 2)
integer,      parameter :: FORM_BOXES(2) = [16, 32]
! the boxes of the planes' and the scale's checks, and their particles per pixel of the box
integer,      parameter :: MAP_BOXES(2)  = [32, 64]
integer,      parameter :: MAP_PER_BOX   = 8

contains

    subroutine run_all_hybrid_cycle_tests
        integer, allocatable :: devs(:)
        integer              :: original
        write(*,'(a)') '**** running all hybrid_cycle tests ****'
        if( .not. fftw_available() )then
            call test_refused_without_fftw()
            return
        endif
        call test_fixture()
        call test_polar_forms(FORM_BOXES(1))
        call test_devices(devs)
        ! The host chain also runs headless. Its peak-memory check needs a working MLX allocator.
        if( size(devs) > 0 ) call mlx_reset_peak_memory()
        call test_chain(.false.)
        if( size(devs) > 0 ) call assert_true(mlx_peak_memory() < 1, 'cpu: the CPU route makes no MLX array')
        call test_handoff(.false.)
        ! the GPU's route selects its device: its fused forms are refused on any other, whatever the default was
        if( any(devs == MLX_DEVICES%gpu) )then
            original = mlx_default_device()
            call mlx_set_default_device(MLX_DEVICES%gpu)
            call test_chain(.true.)
            call test_handoff(.true.)
            call mlx_set_default_device(original)
        endif
        call test_refusals()
    end subroutine run_all_hybrid_cycle_tests

    ! the named-only checks: the polar sections at box 32, the planes from posed particles and the map's scale at
    ! boxes 32 and 64 and at 2 and 5 iterations, the insertion's two forms at the chain's teams
    subroutine run_all_hybrid_cycle_checks_tests
        real(real64) :: amp(2)
        integer      :: it, ib
        write(*,'(a)') '**** running all hybrid_cycle_checks tests ****'
        if( .not. fftw_available() )then
            write(*,'(a)') '    the chain needs FFTW: '//FFTW_MISSING
            return
        endif
        call test_polar_forms(FORM_BOXES(2))
        do it = 1, size(HYBRID_PCG_ITERS)
            do ib = 1, size(MAP_BOXES)
                call test_true_poses(MAP_BOXES(ib), HYBRID_PCG_ITERS(it))
                amp(ib) = map_scale(MAP_BOXES(ib), HYBRID_PCG_ITERS(it))
            end do
            write(*,'(a,i0,a,f7.4,a,f7.4,a,f7.4)') '    edges 1 and 8, the map''s scale at ', HYBRID_PCG_ITERS(it), &
                &' iterations: box 32 ', amp(1), ', box 64 ', amp(2), ', change ', abs(amp(2) / amp(1) - 1._real64)
            call assert_true(abs(amp(2) / amp(1) - 1._real64) <= HYBRID_SCALE_SPREAD, 'edges 1 and 8: the map''s '// &
                &'amplitude over the phantom''s does not change with the box beyond HYBRID_SCALE_SPREAD')
        end do
        call test_teams()
    end subroutine run_all_hybrid_cycle_checks_tests

    ! ---- the fixture -------------------------------------------------------------------------------------------

    ! the tiny fixture: made twice, the same bits; persistent identifiers 1..n, halves alternating (even first),
    ! every form finite, the Cartesian form's Nyquist lines zero, the CTF at the polar samples the CTF of the shell
    subroutine test_fixture
        ! one array, not two scalars: GNU Fortran 15.3 at -O3 reports two scalars' default initialization as a use
        ! of uninitialized bounds once judge_fixture is inlined
        type(hybrid_fixture) :: fx(2)
        write(*,'(a)') 'test_fixture'
        call hybrid_fixture_make(HYBRID_TINY, fx(1))
        call hybrid_fixture_make(HYBRID_TINY, fx(2))
        call judge_fixture(fx(1), fx(2))
    end subroutine test_fixture

    subroutine judge_fixture( a, b )
        type(hybrid_fixture), intent(in) :: a, b
        integer :: i, n, r, k
        n = a%spec%nptcls
        r = a%spec%box / 2
        k = a%spec%kfromto(1)
        call assert_true(all(bits_equal(a%cart, b%cart)) .and. all(bits_equal(a%pft, b%pft)) .and. &
            &all(bits_equal(a%maps, b%maps)) .and. all(bits_equal(a%phantom, b%phantom)), 'the fixture of a seed '// &
            &'is the same bits when made again')
        call assert_true(all(a%id == [(i, i = 1, n)]) .and. all(a%half == [(1 + modulo(i - 1, 2), i = 1, n)]), &
            &'the particles carry their identifiers and alternate halves, the even first')
        call assert_true(all(ieee_is_finite(real(a%cart))) .and. all(ieee_is_finite(real(a%pft))) .and. &
            &all(ieee_is_finite(a%maps)) .and. all(ieee_is_finite(a%ctf)), 'the forms and the maps are finite')
        call assert_true(all(bits_equal(a%cart(-r, :, :), (0._real32, 0._real32))) .and. &
            &all(bits_equal(a%cart(r, :, :), (0._real32, 0._real32))) .and. &
            &all(bits_equal(a%cart(:, -r, :), (0._real32, 0._real32))) .and. &
            &all(bits_equal(a%cart(:, r, :), (0._real32, 0._real32))), 'the Cartesian forms have zero Nyquist lines')
        call assert_true(all(bits_equal(a%pctf(1, k, :), a%ctf(0, -k, :))), 'the polar CTF of a shell is the '// &
            &'Cartesian CTF at that radius')
    end subroutine judge_fixture

    ! edge 3: the polar section of one particle of each half against its image's direct transform (the inverse of the
    ! Cartesian form) at the same samples, in double precision, within HYBRID_POLAR_ERR
    subroutine test_polar_forms( n )
        integer, intent(in) :: n
        type(hybrid_fixture) :: fx
        real(real64)         :: e(2)
        write(*,'(a,i0)') 'test_polar_forms n=', n
        call hybrid_fixture_make(hybrid_fixture_spec(box=n, nptcls=2, nrefs=2, pftsz=n, kfromto=[2, n / 2 - 2]), fx)
        e(1) = hybrid_fixture_polar_error(fx, 1)
        e(2) = hybrid_fixture_polar_error(fx, 2)
        write(*,'(a,i0,a,es10.3,a,es10.3,a,es10.3,a)') '    edge 3, box ', n, ': the polar section against the '// &
            &'image''s direct transform, even ', e(1), ', odd ', e(2), ' (bound ', HYBRID_POLAR_ERR, ')'
        call assert_true(all(e <= HYBRID_POLAR_ERR), 'edge 3: each particle''s polar section is its image''s '// &
            &'transform at the samples within HYBRID_POLAR_ERR')
    end subroutine test_polar_forms

    ! ---- the chain ---------------------------------------------------------------------------------------------

    ! two connected iterations of the tiny chain on a route (the GPU's fused forms where they build), each edge
    ! checked; the plain composition's outputs equal the chain's word for word; on the CPU route no MLX array is made
    subroutine test_chain( l_gpu )
        logical, intent(in) :: l_gpu
        type(hybrid_fixture), target  :: fx
        type(hybrid_cycle)            :: hc, hp, hz
        type(hybrid_cycle_spec)       :: spec
        real(real32),     allocatable :: maps0(:,:,:,:)
        real(real64),     allocatable :: shift0(:,:), prev(:,:), rot1(:,:,:)
        integer                       :: it
        character(len=:), allocatable :: route
        route = trim(merge('gpu', 'cpu', l_gpu))
        write(*,'(a)') 'test_chain '//route
        call hybrid_fixture_make(HYBRID_TINY, fx)
        spec = hybrid_cycle_spec(l_gpu=l_gpu, pcg_iters=HYBRID_PCG_ITERS(1))
        if( l_gpu )then
            if( gather_kernel_builds() )then
                spec%proj_form = PROJ_FORMS%fused
                spec%proj_tile = HYBRID_TINY%nrefs
            endif
            if( cartft_kernel_source_available() ) spec%pose_form = CARTFT_FORMS%fused
        endif
        call hc%new(spec, fx)
        spec%l_plain = .true.
        call hp%new(spec, fx)
        call assert_true(len(hc%message()) == 0 .and. len(hp%message()) == 0, route//': the chains are made: '// &
            &hc%message()//hp%message())
        if( len(hc%message()) > 0 .or. len(hp%message()) > 0 ) return
        do it = 1, 2
            maps0  = hc%maps
            shift0 = hc%poses%sstart
            call hc%prep_refs()
            call hc%match()
            call hc%refine()
            call hc%insert()
            if( len(hc%message()) == 0 ) call check_halves(fx, hc, it, route)
            call hc%reconstruct()
            call hp%iterate()
            call assert_true(len(hc%message()) == 0 .and. len(hp%message()) == 0, route//': iteration '//itoa(it)// &
                &' runs: '//hc%message()//hp%message())
            if( len(hc%message()) > 0 .or. len(hp%message()) > 0 ) exit
            call check_edges(fx, hc, it, maps0, route)
            ! edge 4: the first iteration's pose starts from zero shifts, the second from the first's refined ones
            if( it == 1 )then
                call assert_true(all(bits_equal(shift0, 0._real64)), route//': edge 4: the first pose starts from zero shifts')
            else
                call assert_true(all(bits_equal(shift0, prev)), route//': edge 4: the second pose starts from the '// &
                    &'first''s refined shifts')
            endif
            prev = hc%poses%shift
            if( it == 1 ) rot1 = hc%poses%rot
            call assert_true(same_chain(hc, hp), route//': iteration '//itoa(it)//': the chain hands over its plain '// &
                &'composition''s assignments, poses and maps word for word')
        end do
        ! edge 4: a chain whose second pose is handed zero starts ends elsewhere: the pose reads the starts it is handed
        call hz%new(spec, fx)
        call hz%iterate()
        hz%poses%sstart = 0._real64
        call hz%iterate()
        call assert_true(len(hz%message()) == 0 .and. .not. (all(bits_equal(hz%poses%rot, hc%poses%rot)) .and. &
            &all(bits_equal(hz%poses%shift, hc%poses%shift))), route//': edge 4: the second pose depends on the '// &
            &'starts it is handed')
        call hz%kill()
        ! edge 1: the plain composition started again from the fixture's even map in both halves hands over other poses
        call hp%set_maps(spread(fx%maps(:, :, :, 1), 4, 2))
        call hp%iterate()
        if( allocated(rot1) ) call assert_true(len(hp%message()) == 0 .and. .not. all(bits_equal(hp%poses%rot, rot1)), &
            &route//': edge 1: '// &
            &'the references are the starting maps'': other maps give other poses')
        call hc%kill()
        call hp%kill()
    end subroutine test_chain

    ! what an iteration handed over, edge by edge (the handoff table): maps0 the iteration's starting maps
    subroutine check_edges( fx, hc, it, maps0, route )
        type(hybrid_fixture), intent(in) :: fx
        type(hybrid_cycle),   intent(in) :: hc
        integer,              intent(in) :: it
        real(real32),         intent(in) :: maps0(:,:,:,:)
        character(len=*),     intent(in) :: route
        character(len=:), allocatable :: tag
        real(real64)                  :: m(2, 2), r(3, 3), ang, e4
        integer                       :: i, nrots
        tag   = route//': iteration '//itoa(it)//': '
        nrots = 2 * fx%spec%pftsz
        ! edge 1: the references are those of the iteration's starting maps (the generation the maps carry), finite
        call assert_true(all(ieee_is_finite(maps0)) .and. hc%ref_gen == hc%map_gen - 1, tag//'edge 1: the '// &
            &'references were prepared from the maps the iteration started from')
        ! edge 2: every particle got a reference of its half's bank and an in-plane rotation of the ring
        call assert_true(all(hc%poses%iref >= 1 .and. hc%poses%iref <= fx%spec%nrefs) .and. all(hc%poses%irot >= 1 &
            &.and. hc%poses%irot <= nrots), tag//'edge 2: every particle is assigned a reference and a rotation')
        ! edge 4: the pose's start is blockdiag(M^T, 1) R_ref of the assignment
        e4 = 0._real64
        do i = 1, fx%spec%nptcls
            ang       = 2._real64 * PI * real(hc%poses%irot(i) - 1, real64) / real(nrots, real64)
            m(1, :)   = [cos(ang), sin(ang)]
            m(2, :)   = [-sin(ang), cos(ang)]
            r         = real(fx%rref(:, :, hc%poses%iref(i)), real64)
            r(1:2, :) = matmul(transpose(m), r(1:2, :))
            e4        = nan_max(e4, nan_maxval(abs(r - hc%poses%rstart(:, :, i))))
        end do
        call assert_true(e4 <= 1.e-12_real64, tag//'edge 4: the pose starts at blockdiag(M^T(irot), 1) R_ref')
        ! edge 5: the insertion took each particle's refined pose and shift, in its own half
        call assert_true(all(hc%poses%status /= CARTFT_NOT_ATTEMPTED), tag//'edge 5: every particle''s pose was refined')
        call assert_true(all(bits_equal(hc%poses%rins, real(hc%poses%rot, real32))) .and. &
            &all(bits_equal(hc%poses%sins, hc%poses%shift)), tag//'edge 5: the insertion took the refined poses')
        call assert_true(all(hc%poses%ihalf == fx%half), tag//'edge 5: each particle''s plane went to its own half')
        ! edge 7: the insertion is the host's on both routes (no pull exists for the padded lattice)
        call assert_true(index(hc%routes(4), 'host:') == 1, tag//'edge 7: the planes were accumulated on the host')
        ! edge 8: the PCG ran the setting's iterations on both halves and its maps are finite
        call assert_true(all(hc%niters == hc%spec%pcg_iters), tag//'edge 8: both halves'' solves ran '// &
            &itoa(hc%spec%pcg_iters)//' iterations')
        call assert_true(all(ieee_is_finite(hc%maps)) .and. .not. all(bits_equal(hc%maps, maps0)), tag//'edge 8: the maps the next '// &
            &'iteration takes are finite and are the PCG''s, not the start''s')
    end subroutine check_edges

    ! edges 5 and 6, independently of the driver's own bookkeeping: per half, the tester's planes of the fixture's
    ! particles of that half (CTF X with the refined shift removed, CTF**2, at the refined rotation) accumulated by
    ! the batch walk in a reconstructor of its own give the chain's half's accumulators word for word
    subroutine check_halves( fx, hc, it, route )
        type(hybrid_fixture), intent(in)    :: fx
        type(hybrid_cycle),   intent(inout) :: hc
        integer,              intent(in)    :: it
        character(len=*),     intent(in)    :: route
        type(reconstructor)            :: rec
        type(ori),         allocatable :: os(:)
        type(fplane_type), allocatable :: pl(:)
        complex(real32),   allocatable :: b(:,:,:), bc(:,:,:)
        real(real32),      allocatable :: d(:,:,:), dc(:,:,:)
        real(real64)                   :: arg
        integer                        :: h, i, j, n, r, kh, kk, np
        logical                        :: same
        n    = fx%spec%box
        r    = n / 2
        same = .true.
        do h = 1, 2
            np = count(fx%half == h)
            allocate(os(np), pl(np))
            j = 0
            do i = 1, size(fx%id)
                if( fx%half(i) /= h ) cycle
                j = j + 1
                os(j)%rmat = real(hc%poses%rot(:, :, i), real32)
                allocate(pl(j)%cmplx_plane(-r:r, -r:0), pl(j)%ctfsq_plane(-r:r, -r:0))
                pl(j)%nyq         = r
                pl(j)%cmplx_plane = (0._real32, 0._real32)
                pl(j)%ctfsq_plane = 0._real32
                do kk = -r, 0
                    do kh = -r, r
                        if( kh * kh + kk * kk > r * r ) cycle
                        arg = -2._real64 * PI * (real(kh, real64) * hc%poses%shift(1, i) + real(kk, real64) * &
                            &hc%poses%shift(2, i)) / real(n, real64)
                        pl(j)%cmplx_plane(kh, kk) = cmplx(real(fx%ctf(kh, kk, i), real64) * cmplx(fx%cart(kh, kk, i), &
                            &kind=real64) * cmplx(cos(arg), sin(arg), real64), kind=real32)
                        pl(j)%ctfsq_plane(kh, kk) = fx%ctf(kh, kk, i)**2
                    end do
                end do
            end do
            call rec%new(n, params=parameters(l_mlx=.false.))
            call rec%prep_particles(os)
            call rec%begin_accum()
            call rec%accumulate_batch(pl, np, 1)
            call rec%get_raw_accum(b, d)
            call hc%racc(h)%get_raw_accum(bc, dc)
            same = same .and. all(shape(b) == shape(bc))
            if( same ) same = all(bits_equal(b, bc)) .and. all(bits_equal(d, dc))
            call rec%kill()
            deallocate(os, pl)
        end do
        call assert_true(same, route//': iteration '//itoa(it)//': edges 5 and 6: each half''s accumulators are '// &
            &'those of its own particles'' planes at their refined poses')
    end subroutine check_halves

    ! the chain's and the plain composition's assignments, poses and maps are the same bits
    logical function same_chain( a, b )
        type(hybrid_cycle), intent(in) :: a, b
        same_chain = all(a%poses%iref == b%poses%iref) .and. all(a%poses%irot == b%poses%irot)
        if( same_chain ) same_chain = all(bits_equal(a%poses%rot, b%poses%rot)) .and. &
            &all(bits_equal(a%poses%shift, b%poses%shift))
        if( same_chain ) same_chain = all(bits_equal(a%maps, b%maps))
    end function same_chain

    ! edge 6: the true poses' planes accumulated on the host, the packed accumulators handed to another reconstructor
    ! (the host's or the device's); its maps against the chain's own (the reconstructor's own fold): the host's the
    ! same bits, the device's within the PCG workflow's agreement bound (twice the iterate's frozen tolerance)
    subroutine test_handoff( l_gpu )
        logical, intent(in) :: l_gpu
        type(hybrid_fixture), target      :: fx
        type(hybrid_cycle)                :: hc
        type(reconstructor)               :: rec
        type(pcg_solver_outcome)          :: oc
        complex(real32),      allocatable :: b(:,:,:), bp(:,:,:)
        real(real32),         allocatable :: d(:,:,:), dp(:,:,:), x(:,:,:,:)
        real(real64)                      :: e, bound
        integer                           :: n, h, k
        character(len=:),     allocatable :: route
        route = trim(merge('gpu', 'cpu', l_gpu))
        write(*,'(a)') 'test_handoff '//route
        call hybrid_fixture_make(HYBRID_TINY, fx)
        n = fx%spec%box
        call hc%new(hybrid_cycle_spec(pcg_iters=HYBRID_PCG_ITERS(1)), fx)
        hc%poses%rot   = fx%rot
        hc%poses%shift = fx%shift
        call hc%insert()
        allocate(x(n, n, n, 2), source=0._real32)
        do h = 1, 2
            call hc%racc(h)%get_raw_accum(b, d)
            call pack_raw_accum(n, b, d, bp, dp)
            call rec%new(n, lambda=PCG_LAMBDA, params=parameters(l_mlx=l_gpu))
            call rec%set_window_sphere(WORKFLOW_PCG_MSKRAD_FRAC * real(n, real32))
            call rec%set_raw_accum(bp, dp)
            call rec%end_accum(.true.)
            call rec%solve_accum(x(:, :, :, h), maxits=HYBRID_PCG_ITERS(1), rtol=0._real32, outcome=oc)
            call assert_true(len(rec%message()) == 0, route//': edge 6: the packed accumulators solve: '//rec%message())
            call rec%kill()
        end do
        call hc%reconstruct()
        call assert_true(len(hc%message()) == 0, route//': edge 6: the chain''s own fold solves: '//hc%message())
        if( l_gpu )then
            bound = 0._real64
            do k = 1, size(RECON_PCG_TOLERANCES)
                if( trim(RECON_PCG_TOLERANCES(k)%name) == 'iterate' ) bound = 2._real64 * RECON_PCG_TOLERANCES(k)%frozen
            end do
            e = norm2(real(x, real64) - real(hc%maps, real64)) / norm2(real(hc%maps, real64))
            write(*,'(a,es10.3,a,es10.3,a)') '    edge 6, gpu: the device''s maps from the packed accumulators against '// &
                &'the host''s, relative 2-norm ', e, ' (bound ', bound, ')'
            call assert_true(e <= bound, 'gpu: edge 6: the device''s maps from the handed accumulators are the '// &
                &'host''s within twice the iterate''s frozen tolerance')
        else
            call assert_true(all(bits_equal(x, hc%maps)), 'cpu: edge 6: the packed accumulators handed over give '// &
                &'the maps of the reconstructor''s own fold, word for word')
        endif
        call hc%kill()
    end subroutine test_handoff

    ! the chain's refusals: a stage before new, a setting without a team, matching on references older than the
    ! maps (the stale second iteration), each with its reason
    subroutine test_refusals
        type(hybrid_fixture), target :: fx
        type(hybrid_cycle)           :: hc
        write(*,'(a)') 'test_refusals'
        call hc%iterate()
        call assert_true(index(hc%message(), 'no chain (new)') > 0, 'a stage before new is refused: '//hc%message())
        call hybrid_fixture_make(HYBRID_TINY, fx)
        call hc%new(hybrid_cycle_spec(nthr=0), fx)
        call assert_true(index(hc%message(), 'refused: a team') > 0, 'a setting without a team is refused: '// &
            &hc%message())
        call hc%new(hybrid_cycle_spec(pcg_iters=HYBRID_PCG_ITERS(1)), fx)
        call hc%iterate()
        call hc%match()
        call assert_true(index(hc%message(), 'the references are not those of the current maps') > 0, 'edge 1: '// &
            &'matching on the last iteration''s references is refused: '//hc%message())
        call hc%kill()
    end subroutine test_refusals

    ! without FFTW the chain's host routes are refused with the missing transform's message
    subroutine test_refused_without_fftw
        type(hybrid_fixture), target :: fx
        type(hybrid_cycle)           :: hc
        write(*,'(a)') 'test_refused_without_fftw'
        call hybrid_fixture_make(HYBRID_TINY, fx)
        call hc%new(hybrid_cycle_spec(), fx)
        call assert_true(len(hc%message()) > 0, 'without FFTW the CPU route''s chain is refused: '//hc%message())
    end subroutine test_refused_without_fftw

    ! ---- the named-only checks ---------------------------------------------------------------------------------

    ! edge 5 with the true poses: noise off, the CTF and the shifts on, the planes of the posed particles through the
    ! entry and the PCG's maps against the phantom inside the support, the residual after the least-squares
    ! amplitude within HYBRID_MAP_RESID
    subroutine test_true_poses( n, iters )
        integer, intent(in) :: n, iters
        real(real64) :: t(2, 2)
        write(*,'(a,i0,a,i0)') 'test_true_poses n=', n, ' iters=', iters
        call true_pose_maps(n, iters, .true., t)
        write(*,'(a,2f8.4,a,2f8.4,a,f6.3,a)') '    edge 5: the maps from the true poses: amplitude over the phantom '// &
            &'(even, odd) ', t(1, :), ', relative residual ', t(2, :), ' (bound ', HYBRID_MAP_RESID, ')'
        call assert_true(all(t(2, :) <= HYBRID_MAP_RESID), 'edge 5: the planes of the posed particles reconstruct '// &
            &'the phantom within HYBRID_MAP_RESID')
    end subroutine test_true_poses

    ! the maps' amplitude over the phantom's (the halves' mean) with the noise and the CTF off and the true poses
    real(real64) function map_scale( n, iters )
        integer, intent(in) :: n, iters
        real(real64) :: t(2, 2)
        call true_pose_maps(n, iters, .false., t)
        map_scale = 0.5_real64 * (t(1, 1) + t(1, 2))
    end function map_scale

    ! the maps of the true poses at box n, noise off, CTF on or off: per half (amplitude, residual) against the phantom
    subroutine true_pose_maps( n, iters, l_ctf, t )
        integer,      intent(in)  :: n, iters
        logical,      intent(in)  :: l_ctf
        real(real64), intent(out) :: t(2, 2)
        type(hybrid_fixture), target :: fx
        type(hybrid_cycle)           :: hc
        integer                      :: h
        t = huge(1._real64)
        call hybrid_fixture_make(hybrid_fixture_spec(box=n, nptcls=MAP_PER_BOX * n, nrefs=8, pftsz=n, &
            &kfromto=[2, n / 2 - 2], l_noise=.false., l_ctf=l_ctf), fx)
        call hc%new(hybrid_cycle_spec(nthr=omp_get_max_threads(), pcg_iters=iters), fx)
        hc%poses%rot   = fx%rot
        hc%poses%shift = fx%shift
        call hc%insert()
        call hc%reconstruct()
        call assert_true(len(hc%message()) == 0, 'the true poses reconstruct: '//hc%message())
        if( len(hc%message()) > 0 ) return
        do h = 1, 2
            t(:, h) = hybrid_fixture_map_terms(fx, hc%maps(:, :, :, h), real(WORKFLOW_PCG_MSKRAD_FRAC, real64) * &
                &real(n, real64))
        end do
        call hc%kill()
    end subroutine true_pose_maps

    ! edge 6 at the chain's teams: the true poses' planes of a box-32 fixture through the entry, the walk by batches
    ! and a particle at a time at each team, against a particle at a time on one thread: the same accumulators
    subroutine test_teams
        type(hybrid_fixture), target      :: fx
        type(hybrid_cycle)                :: hc
        complex(real32),      allocatable :: b(:,:,:), bref(:,:,:,:)
        real(real32),         allocatable :: d(:,:,:), dref(:,:,:,:)
        integer                           :: it, h, nthr0, form
        logical                           :: same
        character(len=8)                  :: t
        write(*,'(a)') 'test_teams'
        nthr0 = omp_get_max_threads()
        call hybrid_fixture_make(hybrid_fixture_spec(box=TEAM_BOX, nptcls=TEAM_NPTCLS, nrefs=8, pftsz=TEAM_BOX, &
            &kfromto=[2, TEAM_BOX / 2 - 2]), fx)
        call omp_set_num_threads(1)
        call accumulate(.true.)
        do h = 1, 2
            call hc%racc(h)%get_raw_accum(b, d)
            if( .not. allocated(bref) ) allocate(bref(lbound(b, 1):ubound(b, 1), lbound(b, 2):ubound(b, 2), &
                &lbound(b, 3):ubound(b, 3), 2), dref(lbound(d, 1):ubound(d, 1), lbound(d, 2):ubound(d, 2), &
                &lbound(d, 3):ubound(d, 3), 2))
            bref(:, :, :, h) = b
            dref(:, :, :, h) = d
        end do
        call hc%kill()
        do it = 1, size(TEAMS)
            write(t, '(i0)') TEAMS(it)
            call omp_set_num_threads(TEAMS(it))
            do form = 1, 2
                call accumulate(form == 1)
                same = .true.
                do h = 1, 2
                    call hc%racc(h)%get_raw_accum(b, d)
                    same = same .and. all(bits_equal(real(b), real(bref(:, :, :, h)))) .and. &
                        &all(bits_equal(aimag(b), aimag(bref(:, :, :, h)))) .and. all(bits_equal(d, dref(:, :, :, h)))
                end do
                call hc%kill()
                call assert_true(same, 'edge 6: at a team of '//trim(t)//' the walk '//trim(merge('a particle at a time', &
                    &'by batches          ', form == 1))//' hands the PCG the bytes of a particle at a time on one thread')
            end do
        end do
        call omp_set_num_threads(nthr0)

      contains

        ! the true poses' planes accumulated by the chain's insertion, its plain form (a particle at a time) or by batches
        subroutine accumulate( l_plain )
            logical, intent(in) :: l_plain
            call hc%new(hybrid_cycle_spec(nthr=omp_get_max_threads(), l_plain=l_plain), fx)
            hc%poses%rot   = fx%rot
            hc%poses%shift = fx%shift
            call hc%insert()
            call assert_true(len(hc%message()) == 0, 'edge 6: the planes are accumulated: '//hc%message())
        end subroutine accumulate

    end subroutine test_teams

    pure function itoa( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa

end module mlxf_toy_hybrid_cycle_tester
