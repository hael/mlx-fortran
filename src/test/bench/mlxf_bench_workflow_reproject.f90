!@descr: the workflow benchmark's reproject workflow: one state's two half volumes projected into the polar calculator's reference bank and memoized, as SIMPLE prepares its references, on the host route with FFTW's transforms or with the GPU's fused gather and device route
! The data are synthetic, as the projector benchmark's: per half a volume of seeded Gaussian blobs inside a sphere
! plus that half's noise, and the spiral of directions. A pass runs SIMPLE's reprojection of each half (new,
! set_rmat and pad_fft; expand_cmat; vol_pad2ref_pfts_opt, then the kills) and memoize_refs. Every part does all of
! it, as every part of SIMPLE prepares its own references. For the agreement of the modes each route keeps its
! projected sections, and the host route every sample's value by the stencil in double precision and its scale.
submodule (mlxf_bench_workflow) mlxf_bench_workflow_reproject
use mlxf,                         only: mlx_synchronize
use mlxf_test_defs,               only: OSMPL_PAD_FAC, PROJ_FORMS, PROJ_TG_DEFAULT, PROJ_TILE_DEFAULT, PROJ_TIE_MARGIN, &
                                        PROJ_BENCH_ERR, POLAR_ROW_FACTOR, POLARFT_REF_ROUTES, POLARFT_TAILS, &
                                        WORKFLOW_MATCH_BT, WORKFLOW_MATCH_RT, WORKFLOW_REPROJECT_SEED, &
                                        WORKFLOW_REF_REPROJECT
use mlxf_toy_polarft_calc,        only: vol_pad2ref_pfts_opt
use mlxf_toy_projector_pft_batch, only: fproject_polar_batch_opt
use mlxf_toy_projector_workspace, only: gather_kernel_builds
use mlxf_oracle_projection,       only: oracle_proj_stencil
use mlxf_test_random,             only: set_fixed_seed, seeded_random
implicit none

! the stages of a pass: the three steps of each half, then the memoization of both
character(len=*), parameter :: STAGES(7) = [character(len=20) :: 'pad_fft', 'expand_cmat', 'vol_pad2ref_pfts_opt', &
    &'pad_fft', 'expand_cmat', 'vol_pad2ref_pfts_opt', 'memoize_refs']

! the volumes: blobs inside this fraction of the box (as a radius), their number, their widths as fractions of the
! box and their amplitudes, the noise of each half
real(real64),     parameter :: BLOB_RADIUS  = 0.3625_real64
integer,          parameter :: NBLOBS       = 48
real(real64),     parameter :: BLOB_SIG(2)  = [0.0125_real64, 0.0375_real64]
real(real64),     parameter :: BLOB_AMP(2)  = [0.3_real64, 1._real64]
real(real64),     parameter :: PARITY_NOISE = 0.05_real64
! the golden angle in degrees
real(real64),     parameter :: GOLDEN       = 180._real64 * (3._real64 - sqrt(5._real64))
real(real64),     parameter :: PI           = acos(-1._real64)

contains

    module subroutine reproject_prepare( self, cfg, msg )
        class(wf_reproject),           intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
        type(parameters) :: pp
        integer(int64)   :: c0, c1, rate
        integer          :: h, n, nk
        msg = ''
        n   = cfg%ws%box
        nk  = cfg%ws%kto - cfg%ws%kfrom + 1
        allocate(self%vols(n, n, n, 2))
        do h = 1, 2
            self%vols(:, :, :, h) = blob_volume(n, WORKFLOW_REPROJECT_SEED, h)
        end do
        self%eul = spiral(cfg%ws%nrefs)
        ! the GPU's forms explicitly: the fused gather of all directions in one tile where MLX builds its kernel
        ! (the graph form in its reference tile otherwise), the device route, the fused tail's tiles
        self%form = PROJ_FORMS%graph
        self%tile = PROJ_TILE_DEFAULT
        if( cfg%l_gpu )then
            if( gather_kernel_builds() )then
                self%form = PROJ_FORMS%fused
                self%tile = cfg%ws%nrefs
            endif
        endif
        ! the memoization is host code where the references pass through the host: FFTW's wherever the build has it
        self%params = parameters(pftsz=cfg%ws%pftsz, box=n, nthr=cfg%nthr, nspace=cfg%ws%nrefs, nstates=1, box_crop=n, &
            &l_mlx=cfg%l_gpu, l_fft=(.not. cfg%l_gpu) .or. fftw_available())
        allocate(self%pftc)
        call self%pftc%new(self%params, cfg%ws%nrefs, [1, 1], [cfg%ws%kfrom, cfg%ws%kto])
        if( note(self%pftc%message()) ) return
        if( cfg%l_gpu )then
            call self%pftc%set_ref_route(POLARFT_REF_ROUTES%device)
            if( note(self%pftc%message()) ) return
            call self%pftc%set_tail_form(POLARFT_TAILS%metal)
            if( note(self%pftc%message()) ) return
            call self%pftc%set_tile_plan(WORKFLOW_MATCH_BT, WORKFLOW_MATCH_RT)
            if( note(self%pftc%message()) ) return
        endif
        if( cfg%l_agree )then
            allocate(self%refs(cfg%ws%pftsz, nk, cfg%ws%nrefs, 2))
            if( .not. cfg%l_gpu ) allocate(self%scale(cfg%ws%pftsz, nk, cfg%ws%nrefs, 2), self%tie(cfg%ws%pftsz, nk, &
                &cfg%ws%nrefs), self%yo(cfg%ws%pftsz, nk, cfg%ws%nrefs, 2))
        endif
        ! a measured plan of the padded cube is made here, outside the passes; a pass's projector plans it again from
        ! the process's wisdom
        if( cfg%l_measure .and. .not. cfg%l_gpu )then
            pp                = self%params
            pp%l_fftw_measure = .true.
            call system_clock(c0, rate)
            call self%vol_pad%new(OSMPL_PAD_FAC * [n, n, n], 1._real32, params=pp)
            call system_clock(c1)
            self%plan_s = real(c1 - c0, real64) / real(rate, real64)
            if( note(self%vol_pad%message()) ) return
            call self%vol_pad%kill()
        endif

      contains

        ! keeps the first refusal in msg; true when there is one
        logical function note( m )
            character(len=*), intent(in) :: m
            if( len(msg) == 0 .and. len(m) > 0 ) msg = m
            note = len(msg) > 0
        end function note

    end subroutine reproject_prepare

    ! the volume of half h in a box of side n: blobs seeded by seed inside the sphere, the same in both halves, plus
    ! the half's own noise inside it (seeded by seed + h)
    module function blob_volume( n, seed, h ) result(v)
        integer, intent(in) :: n, seed, h
        real(real32), allocatable :: v(:,:,:)
        real(real64), allocatable :: w(:,:,:)
        real(real64)              :: c(3, NBLOBS), sig(NBLOBS), amp(NBLOBS), u(5), x(3), r2, rad
        integer                   :: b, i, j, k, lo(3), hi(3)
        rad = BLOB_RADIUS * real(n, real64)
        call set_fixed_seed(seed)
        do b = 1, NBLOBS
            do
                call seeded_random(u)
                c(:, b) = (2._real64 * u(1:3) - 1._real64) * rad
                sig(b)  = (BLOB_SIG(1) + (BLOB_SIG(2) - BLOB_SIG(1)) * u(4)) * real(n, real64)
                amp(b)  = BLOB_AMP(1) + (BLOB_AMP(2) - BLOB_AMP(1)) * u(5)
                if( norm2(c(:, b)) + 2._real64 * sig(b) <= rad ) exit
            end do
        end do
        allocate(w(n, n, n), source=0._real64)
        do b = 1, NBLOBS
            lo = max(1, floor(c(:, b) - 4._real64 * sig(b)) + 1 + n / 2)
            hi = min(n, ceiling(c(:, b) + 4._real64 * sig(b)) + 1 + n / 2)
            do k = lo(3), hi(3)
                do j = lo(2), hi(2)
                    do i = lo(1), hi(1)
                        x  = real([i, j, k] - 1 - n / 2, real64)
                        r2 = sum((x - c(:, b))**2)
                        w(i, j, k) = w(i, j, k) + amp(b) * exp(-r2 / (2._real64 * sig(b)**2))
                    end do
                end do
            end do
        end do
        call set_fixed_seed(seed + h)
        do k = 1, n
            do j = 1, n
                do i = 1, n
                    x = real([i, j, k] - 1 - n / 2, real64)
                    if( sum(x**2) <= rad**2 )then
                        call seeded_random(u(1))
                        w(i, j, k) = w(i, j, k) + PARITY_NOISE * (2._real64 * u(1) - 1._real64)
                    endif
                end do
            end do
        end do
        v = real(w, real32)
    end function blob_volume

    ! the spiral of n directions: polar angle acos(1 - (2i - 1)/n), azimuth i times the golden angle, in-plane angle
    ! 0, as SIMPLE's euler2m (double precision, rounded once)
    function spiral( n ) result(rots)
        integer, intent(in) :: n
        real(real32), allocatable :: rots(:,:,:)
        real(real64)              :: r1(3, 3), r2(3, 3), r21(3, 3), th, ph
        integer                   :: i
        allocate(rots(3, 3, n))
        do i = 1, n
            ph  = modulo(real(i, real64) * GOLDEN, 360._real64) * PI / 180._real64
            th  = acos(1._real64 - real(2 * i - 1, real64) / real(n, real64))
            r1  = reshape([cos(ph), -sin(ph), 0._real64, sin(ph), cos(ph), 0._real64, 0._real64, 0._real64, 1._real64], &
                &[3, 3])
            r2  = reshape([cos(th), 0._real64, sin(th), 0._real64, 1._real64, 0._real64, -sin(th), 0._real64, cos(th)], &
                &[3, 3])
            r21 = matmul(r2, r1)
            rots(:, :, i) = real(r21, real32)
        end do
    end function spiral

    pure module integer function reproject_nstages( self )
        class(wf_reproject), intent(in) :: self
        reproject_nstages = size(STAGES)
    end function reproject_nstages

    module function reproject_stage_name( self, k ) result(s)
        class(wf_reproject), intent(in) :: self
        integer,             intent(in) :: k
        character(len=:), allocatable :: s
        s = trim(STAGES(k))
    end function reproject_stage_name

    module subroutine reproject_stage( self, cfg, k )
        class(wf_reproject), intent(inout) :: self
        type(workflow_cfg),  intent(in)    :: cfg
        integer,             intent(in)    :: k
        type(parameters) :: pp
        integer          :: h, n, i
        if( len(self%msg) > 0 ) return
        n = cfg%ws%box
        h = (k - 1) / 3 + 1
        select case( STAGES(k) )
            case( 'pad_fft' )
                ! the half's volume and its padded projector made, the volume padded and transformed
                call self%vol%new([n, n, n], 1._real32, params=self%params)
                if( note('new', self%vol%message()) ) return
                call self%vol%set_rmat(self%vols(:, :, :, h), .false.)
                pp                = self%params
                pp%l_fftw_measure = cfg%l_measure
                call self%vol_pad%new(OSMPL_PAD_FAC * [n, n, n], 1._real32, params=pp)
                if( note('new', self%vol_pad%message()) ) return
                if( cfg%l_gpu )then
                    call self%vol_pad%set_fproject_form(self%form)
                    call self%vol_pad%set_fproject_tile(self%tile, PROJ_TG_DEFAULT)
                    if( note('set_fproject_tile', self%vol_pad%message()) ) return
                endif
                call self%vol%pad_fft(self%vol_pad)
                if( note('pad_fft', self%vol%message()) ) return
            case( 'expand_cmat' )
                call self%vol_pad%expand_cmat()
                if( note('expand_cmat', self%vol_pad%message()) ) return
            case( 'vol_pad2ref_pfts_opt' )
                call vol_pad2ref_pfts_opt(self%pftc, self%vol_pad, self%eul, 1, h == 1)
                if( note('vol_pad2ref_pfts_opt', self%pftc%message()) ) return
                if( cfg%l_agree )then
                    ! the projected sections: the device route's from the calculator; the host route's, which the
                    ! calculator keeps only as memos, by the batch projector once more, with every sample's scale
                    if( cfg%l_gpu )then
                        do i = 1, cfg%ws%nrefs
                            call self%pftc%get_ref_pft(i, h == 1, self%refs(:, :, i, h))
                            if( note('get_ref_pft', self%pftc%message()) ) return
                        end do
                    else
                        call fproject_polar_batch_opt(self%vol_pad, self%eul, cfg%ws%nrefs, self%pftc, self%refs(:, :, :, h))
                        if( note('fproject_polar_batch_opt', self%vol_pad%message()) ) return
                        call sample_scales(self, h)
                    endif
                endif
                call self%vol_pad%kill()
                call self%vol_pad%kill_expanded()
                call self%vol%kill()
            case default
                call self%pftc%memoize_refs()
                if( note('memoize_refs', self%pftc%message()) ) return
        end select

      contains

        ! keeps the first refusal in the workflow's message; true when there is one
        logical function note( what, m )
            character(len=*), intent(in) :: what, m
            if( len(self%msg) == 0 .and. len(m) > 0 ) self%msg = 'reproject: '//what//': '//m
            note = len(self%msg) > 0
        end function note

    end subroutine reproject_stage

    module subroutine reproject_parts( self, l_on )
        class(wf_reproject), intent(inout) :: self
        logical,             intent(in)    :: l_on
        call self%pftc%set_prep_profile(l_on)
    end subroutine reproject_parts

    ! the references' preparation in its parts over the pass (both halves), beside the pass's stages (ts): the
    ! grouped rows prepare_references_total (the padded transforms, the expansions, the projections, the
    ! memoization with its tiles) and projection_and_memoize (the projections and the memoization, which on the host
    ! route the setters' flushes share)
    module subroutine reproject_part_rows( self, ts, rec )
        class(wf_reproject), intent(in)    :: self
        real(real64),        intent(in)    :: ts(:)
        type(bench_record),  intent(inout) :: rec
        character(len=:), allocatable :: names(:)
        real(real64),     allocatable :: s(:)
        real(real64)                  :: proj
        character(len=24)             :: b
        integer                       :: j, k
        call self%pftc%prep_profile_seconds(names, s)
        do j = 1, size(names)
            write(b, '(es12.5)') s(j)
            call rec%add('parts references '//trim(names(j))//' (s)', trim(adjustl(b)))
        end do
        write(b, '(es12.5)') sum(s)
        call rec%add('parts references, the parts summed (s)', trim(adjustl(b)))
        proj = 0._real64
        do k = 1, size(STAGES)
            if( STAGES(k) == 'vol_pad2ref_pfts_opt' .or. STAGES(k) == 'memoize_refs' ) proj = proj + ts(k)
        end do
        write(b, '(es12.5)') sum(ts)
        call rec%add('parts prepare_references_total (s)', trim(adjustl(b)))
        write(b, '(es12.5)') proj
        call rec%add('parts projection_and_memoize (s)', trim(adjustl(b)))
    end subroutine reproject_part_rows

    ! every sample of half h by the stencil in double precision from the single-precision inputs and the host's
    ! expanded cube, its scale (8 times the sum of |w f| of its 27 terms), and whether a coordinate lies near a tie of the stencil's
    ! rounding (where the routes' stencils may differ; such a sample is counted, not judged)
    subroutine sample_scales( self, h )
        class(wf_reproject), intent(inout) :: self
        integer,             intent(in)    :: h
        real(real32), allocatable :: tmp(:,:), hk(:,:,:)
        real(real64)              :: t(3), w(3, 3), s
        complex(real64)           :: y
        integer                   :: hs(3, 3), kfromto(2), pftsz, nk, i, k, ip, a, i1, i2, i3
        kfromto = self%pftc%get_kfromto()
        pftsz   = self%pftc%get_pftsz()
        nk      = kfromto(2) - kfromto(1) + 1
        allocate(tmp(kfromto(1):kfromto(2), pftsz), hk(2, pftsz, nk))
        call self%pftc%get_polar_coords(1, tmp)
        hk(1, :,:) = real(OSMPL_PAD_FAC, real32) * transpose(tmp)
        call self%pftc%get_polar_coords(2, tmp)
        hk(2, :,:) = real(OSMPL_PAD_FAC, real32) * transpose(tmp)
        !$omp parallel do schedule(static) default(shared) proc_bind(close) &
        !$omp private(i, k, ip, a, i1, i2, i3, t, w, hs, s, y)
        do i = 1, size(self%eul, 3)
            do k = 1, nk
                do ip = 1, pftsz
                    do a = 1, 3
                        t(a) = real(hk(1, ip, k), real64) * real(self%eul(1, a, i), real64) + &
                               &real(hk(2, ip, k), real64) * real(self%eul(2, a, i), real64)
                        call oracle_proj_stencil(t(a), hs(:, a), w(:, a))
                    end do
                    if( h == 1 ) self%tie(ip, k, i) = any(abs(t - (floor(t) + 0.5_real64)) < PROJ_TIE_MARGIN)
                    s = 0._real64
                    y = cmplx(0._real64, 0._real64, real64)
                    do i3 = 1, 3
                        do i2 = 1, 3
                            do i1 = 1, 3
                                s = s + abs(w(i1, 1) * w(i2, 2) * w(i3, 3)) * &
                                    &real(abs(self%vol_pad%cmat_exp(hs(i1, 1), hs(i2, 2), hs(i3, 3))), real64)
                                y = y + w(i1, 1) * w(i2, 2) * w(i3, 3) * &
                                    &cmplx(self%vol_pad%cmat_exp(hs(i1, 1), hs(i2, 2), hs(i3, 3)), kind=real64)
                            end do
                        end do
                    end do
                    self%scale(ip, k, i, h) = real(OSMPL_PAD_FAC**3, real64) * s
                    self%yo(ip, k, i, h)    = real(OSMPL_PAD_FAC**3, real64) * y
                end do
            end do
        end do
        !$omp end parallel do
    end subroutine sample_scales

    ! the device's queue complete
    module subroutine reproject_settle( self, cfg )
        class(wf_reproject), intent(inout) :: self
        type(workflow_cfg),  intent(in)    :: cfg
        if( cfg%l_gpu ) call mlx_synchronize()
    end subroutine reproject_settle

    ! the samples of both halves' banks
    module subroutine reproject_units( self, cfg, n, unit )
        class(wf_reproject),           intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
        n    = 2._real64 * real(cfg%ws%pftsz, real64) * real(cfg%ws%kto - cfg%ws%kfrom + 1, real64) * &
            &real(cfg%ws%nrefs, real64)
        unit = 'samples'
    end subroutine reproject_units

    module subroutine reproject_context( self, cfg, rec )
        class(wf_reproject), intent(in)    :: self
        type(workflow_cfg),  intent(in)    :: cfg
        type(bench_record),  intent(inout) :: rec
        character(len=32) :: b
        real(real64)      :: n
        if( cfg%l_gpu )then
            call rec%add('forms', 'MLX backend: the '//trim(merge('fused', 'graph', self%form == PROJ_FORMS%fused))// &
                &' gather in tiles of '//itoa_r(self%tile)//' directions, the device route into the calculator, '// &
                &'tiles of '//itoa_r(WORKFLOW_MATCH_BT)//' particles x '//itoa_r(WORKFLOW_MATCH_RT)//' references')
        else
            call rec%add('forms', 'host route: FFTW''s 3D transform, the expansion and the gather under the team '// &
                &'(one direction per iteration), the memoization with FFTW''s forward transforms (l_fft)')
        endif
        call rec%add('directions', itoa_r(cfg%ws%nrefs)//' per half, one state; every part projects all of them')
        call rec%add('rings', 'pftsz '//itoa_r(cfg%ws%pftsz)//', shells '//itoa_r(cfg%ws%kfrom)//' to '// &
            &itoa_r(cfg%ws%kto))
        if( cfg%ws%box == 160 )then
            write(b, '(es14.6)') WORKFLOW_REF_REPROJECT
            call rec%add('reference vol_pad2ref_pfts_opt', trim(adjustl(b))//' thread-seconds per sample')
        endif
        n = 2._real64 * real(cfg%ws%pftsz, real64) * real(cfg%ws%kto - cfg%ws%kfrom + 1, real64) * &
            &real(cfg%ws%nrefs, real64)
        write(b, '(es14.6)') n
        call rec%add('units vol_pad2ref_pfts_opt', trim(adjustl(b))//' samples')
    end subroutine reproject_context

    ! the host route's sections (self) and the GPU's (other) at the workflow's geometry, where the single-precision
    ! coordinates carry the error: each route within the gate of the bench's frozen accuracy (POLAR_ROW_FACTOR times
    ! PROJ_BENCH_ERR) of the stencil in double precision on the host's cube, and the two within the sum of the two
    ! gates of each other, relative to the sample's scale; samples near a tie of the rounding are reported apart
    module subroutine reproject_agree( self, other, msg )
        class(wf_reproject),           intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
        real(real64) :: err(3), etie, e(3), gate, sc
        integer      :: h, i, k, ip, ntie, nbad(3)
        msg = 'the GPU route is not a reproject workflow'
        select type( other )
            type is( wf_reproject )
                msg = ''
                if( .not. allocated(self%refs) .or. .not. allocated(other%refs) .or. .not. allocated(self%scale) )then
                    msg = 'a route kept no sections'
                    return
                endif
                gate = POLAR_ROW_FACTOR * PROJ_BENCH_ERR
                err  = 0._real64
                etie = 0._real64
                nbad = 0
                do h = 1, 2
                    do i = 1, size(self%refs, 3)
                        do k = 1, size(self%refs, 2)
                            do ip = 1, size(self%refs, 1)
                                sc   = max(self%scale(ip, k, i, h), tiny(1._real64))
                                e(1) = abs(cmplx(self%refs(ip, k, i, h), kind=real64) - self%yo(ip, k, i, h)) / sc
                                e(2) = abs(cmplx(other%refs(ip, k, i, h), kind=real64) - self%yo(ip, k, i, h)) / sc
                                e(3) = abs(cmplx(self%refs(ip, k, i, h), kind=real64) - &
                                    &cmplx(other%refs(ip, k, i, h), kind=real64)) / sc
                                if( self%tie(ip, k, i) )then
                                    etie = max(etie, e(3))
                                else
                                    ! a NaN counts as beyond its gate
                                    if( .not. e(1) <= gate ) nbad(1) = nbad(1) + 1
                                    if( .not. e(2) <= gate ) nbad(2) = nbad(2) + 1
                                    if( .not. e(3) <= 2._real64 * gate ) nbad(3) = nbad(3) + 1
                                    err = max(err, e)
                                endif
                            end do
                        end do
                    end do
                end do
                ntie = count(self%tie)
                write(*,'(a,es10.3,a,es10.3,a,es10.3,a)') '    sections against the stencil in double: cpu ', err(1), &
                    &', gpu ', err(2), ' (gate ', gate, ')'
                write(*,'(a,es10.3,a,es10.3,a,i0,a,i0,a,es10.3,a)') '    sections differ by ', err(3), ' (bound ', &
                    &2._real64 * gate, ') over ', 2 * (size(self%tie) - ntie), ' judged samples; near ties ', 2 * ntie, &
                    &' (largest difference ', etie, ', reported)'
                if( nbad(1) > 0 ) msg = msg//' cpu sections beyond the gate: '//itoa_r(nbad(1))
                if( nbad(2) > 0 ) msg = msg//' gpu sections beyond the gate: '//itoa_r(nbad(2))
                if( nbad(3) > 0 ) msg = msg//' sections beyond the bound: '//itoa_r(nbad(3))
                if( .not. maxval(self%scale) > 0._real64 ) msg = msg//' no sample has a scale'
        end select
    end subroutine reproject_agree

    module subroutine reproject_kill( self )
        class(wf_reproject), intent(inout) :: self
        call self%vol_pad%kill()
        call self%vol_pad%kill_expanded()
        call self%vol%kill()
        if( allocated(self%pftc) )then
            call self%pftc%kill()
            deallocate(self%pftc)
        endif
        if( allocated(self%vols) ) deallocate(self%vols)
        if( allocated(self%refs) ) deallocate(self%refs)
        if( allocated(self%scale) ) deallocate(self%scale)
        if( allocated(self%yo) ) deallocate(self%yo)
    end subroutine reproject_kill

    pure function itoa_r( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa_r

end submodule mlxf_bench_workflow_reproject
