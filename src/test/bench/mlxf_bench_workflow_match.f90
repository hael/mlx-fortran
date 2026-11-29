!@descr: the workflow benchmark's match workflow: a part's particles scored against both halves' references in the dense table, as SIMPLE's strategy fills it, on the host route with FFTW's transform or on the device's fused tail
! The data are synthetic, as the polar table benchmark's: per half WORKFLOW_MATCH_POOL reference rings with
! amplitudes decaying over the shells (references reuse them in turn), particle g in the even half when g is odd,
! its ring the CTF times a rotated reference ring plus noise (seeded by WORKFLOW_MATCH_SEED + g, so a particle is
! the same in every split), shell weights k / sigma2. The references are set and memoized once; a pass sets the
! part's particles and memoizes them, fills the table (the posterior draw of every pair), then reads the entries
! and takes each particle's best pair, which stands for SIMPLE's assignment (the toy has none).
submodule (mlxf_bench_workflow) mlxf_bench_workflow_match
use mlxf,              only: mlx_synchronize
use mlxf_test_defs,    only: PFTC_BLOCK_NB, POLARFT_TAILS, POLAR_ROW_FACTOR, POLAR_FIXTURE_ERR_CPU, POLAR_DIST_VALID, &
                             WORKFLOW_MATCH_SEED, WORKFLOW_MATCH_POOL, WORKFLOW_MATCH_BT, WORKFLOW_MATCH_RT, &
                             WORKFLOW_REF_MATCH, polar_table_entries, polar_row_check
use mlxf_oracle_polar, only: polar_compare_rows, polar_draws_off, polar_keyed_u
use mlxf_test_utils,   only: set_fixed_seed
use mlxf_test_fftw,    only: fftw_available
implicit none

character(len=*), parameter :: STAGES(3) = [character(len=16) :: 'memoize_ptcls', 'fill_tab', 'assign']

contains

    module subroutine match_prepare( self, cfg, msg )
        class(wf_match),               intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
        complex(real64), allocatable :: pool(:,:,:,:)
        real(real32),    allocatable :: re(:,:), im(:,:), s2(:,:)
        real(real64)                 :: amp
        integer                      :: nk, npool, npart, h, r, k, g
        msg   = ''
        npart = cfg%hi - cfg%lo + 1
        nk    = cfg%ws%kto - cfg%ws%kfrom + 1
        npool = min(WORKFLOW_MATCH_POOL, cfg%ws%nrefs)
        if( npart < 1 )then
            msg = 'the match workflow: a part without particles'
            return
        endif
        ! the references' rings and the shell weights, the same in every part
        call set_fixed_seed(WORKFLOW_MATCH_SEED)
        allocate(s2(nk, 2), re(cfg%ws%pftsz, nk), im(cfg%ws%pftsz, nk), pool(cfg%ws%pftsz, nk, npool, 2), &
            &self%w(nk, 2))
        call random_number(s2)
        do h = 1, 2
            do k = 1, nk
                self%w(k, h) = real(real(real(cfg%ws%kfrom + k - 1, real64) / (0.5_real64 + real(s2(k, h), real64)), &
                    &real32), real64)
            end do
            do r = 1, npool
                call random_number(re)
                call random_number(im)
                do k = 1, nk
                    amp = exp(-real(k - 1, real64) / real(max(1, nk / 2), real64))
                    pool(:, k, r, h) = cmplx(real(2 * re(:, k) - 1, real64) * amp, real(2 * im(:, k) - 1, real64) * &
                        &amp, real64)
                end do
            end do
        end do
        call make_particles(self, cfg, pool)
        ! the calculator of the part's particles, its references memoized once (both halves); the GPU's forms
        ! explicitly: the fused tail on the canonical tile plan. The memoization is host code in both modes: its
        ! transforms are FFTW's wherever the build has it
        self%params = parameters(pftsz=cfg%ws%pftsz, box=cfg%ws%box, nthr=cfg%nthr, l_mlx=cfg%l_gpu, &
            &l_fft=(.not. cfg%l_gpu) .or. fftw_available())
        allocate(self%pftc)
        call self%pftc%new(self%params, cfg%ws%nrefs, [cfg%lo, cfg%hi], [cfg%ws%kfrom, cfg%ws%kto])
        if( note(self%pftc%message()) ) return
        call self%pftc%set_sigma2_weights(self%w)
        if( note(self%pftc%message()) ) return
        if( cfg%l_gpu )then
            call self%pftc%set_tail_form(POLARFT_TAILS%metal)
            if( note(self%pftc%message()) ) return
            call self%pftc%set_tile_plan(WORKFLOW_MATCH_BT, WORKFLOW_MATCH_RT)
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
        ! the driver of the part's particles: its draws keyed by the data's seed and the references' indices
        self%pids = [(g, g = cfg%lo, cfg%hi)]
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
        allocate(self%best(npart))
        self%best = 0

      contains

        ! keeps the first refusal in msg; true when there is one
        logical function note( m )
            character(len=*), intent(in) :: m
            if( len(msg) == 0 .and. len(m) > 0 ) msg = m
            note = len(msg) > 0
        end function note

    end subroutine match_prepare

    ! the part's particles: ring, CTF in [0.2, 1), temperature, from the seed of each particle's global index
    subroutine make_particles( self, cfg, pool )
        class(wf_match),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        complex(real64),    intent(in)    :: pool(:,:,:,:)
        real(real32),    allocatable :: re(:,:), noise(:,:,:)
        complex(real64), allocatable :: z(:)
        real(real64)                 :: amp
        integer                      :: nk, n, nrots, npart, g, i, h, src, shift, k, j
        nk    = size(pool, 2)
        n     = cfg%ws%pftsz
        nrots = 2 * n
        npart = cfg%hi - cfg%lo + 1
        allocate(self%x(n, nk, npart), self%ctf(n, nk, npart), self%temps(npart), re(n, nk), noise(n, nk, 2), z(nrots))
        do g = cfg%lo, cfg%hi
            i     = g - cfg%lo + 1
            h     = merge(1, 2, mod(g, 2) == 1)
            src   = mod(7 * g, size(pool, 3)) + 1
            shift = mod(13 * g, nrots)
            call set_fixed_seed(WORKFLOW_MATCH_SEED + g)
            call random_number(re)
            call random_number(noise)
            self%ctf(:, :, i) = real(0.2_real64 + 0.8_real64 * real(re, real64), real32)
            do k = 1, nk
                amp = exp(-real(k - 1, real64) / real(max(1, nk / 2), real64))
                z(1:n)       = pool(:, k, src, h)
                z(n+1:nrots) = conjg(pool(:, k, src, h))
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
    end function match_nstages

    module function match_stage_name( self, k ) result(s)
        class(wf_match), intent(in) :: self
        integer,         intent(in) :: k
        character(len=:), allocatable :: s
        s = trim(STAGES(k))
    end function match_stage_name

    module subroutine match_stage( self, cfg, k )
        class(wf_match),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
        integer :: i, g, j
        if( len(self%msg) > 0 ) return
        select case( k )
            case( 1 )
                ! the part's particles read and prepared, then memoized
                do i = 1, size(self%pids)
                    g = self%pids(i)
                    call self%pftc%set_eo(g, mod(g, 2) == 1)
                    call self%pftc%set_ptcl_ctfmat(g, self%ctf(:, :, i))
                    call self%pftc%set_ptcl_pft(g, self%x(:, :, i))
                    if( len(self%pftc%message()) > 0 )then
                        self%msg = 'match: '//self%pftc%message()
                        return
                    endif
                end do
                call self%pftc%memoize_ptcls()
                if( len(self%pftc%message()) > 0 ) self%msg = 'match: memoize_ptcls: '//self%pftc%message()
            case( 2 )
                call self%tab%fill_tab_range(1, size(self%pids))
                if( len(self%tab%message()) > 0 ) self%msg = 'match: fill_tab_range: '//self%tab%message()
            case default
                ! the entries, and each particle's best pair (its smallest drawn distance; the first reference on a tie)
                call self%tab%batch_entries(self%dists, self%irots, self%order)
                if( cfg%l_agree ) call self%tab%batch_full_rows(self%rows)
                do j = 1, size(self%order)
                    self%best(self%order(j)) = minloc(self%dists(:, j), dim=1)
                end do
        end select
    end subroutine match_stage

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
        unit = 'pairs'
    end subroutine match_units

    module subroutine match_context( self, cfg, rec )
        class(wf_match),    intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
        character(len=32) :: b
        integer           :: h
        if( cfg%l_gpu )then
            call rec%add('forms', 'MLX backend: the fused tail, tiles of '//itoa_m(WORKFLOW_MATCH_BT)//' particles x '// &
                &itoa_m(WORKFLOW_MATCH_RT)//' references, blocks of '//itoa_m(gpu_block(self, cfg))//' particles, one in flight')
        else
            call rec%add('forms', 'host route: SIMPLE''s block kernel in single precision, blocks of '// &
                &itoa_m(PFTC_BLOCK_NB)//' particles under the team, FFTW''s inverse transform (l_fft)')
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
        write(b, '(es14.6)') real(size(self%pids), real64) * real(cfg%ws%nrefs, real64)
        call rec%add('units fill_tab', trim(adjustl(b))//' pairs')
        h = 0
        if( allocated(self%best) ) h = count(self%best == 1)
        call rec%add('best pair is reference 1', itoa_m(h)//' particles')
    end subroutine match_context

    ! the CPU route's rows (self) and the GPU's (other) within the sum of the two routes' frozen bounds (each
    ! POLAR_ROW_FACTOR times the CPU calibration's e_cpu), every entry valid or invalid on both, and each route's
    ! draws on its own rows; the pairs whose minimising or drawn rotation differs are reported
    module subroutine match_agree( self, other, msg )
        class(wf_match),               intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
        type(polar_table_entries) :: ent
        type(polar_row_check)     :: chk
        real(real32), allocatable :: u(:,:)
        real(real64)              :: bound
        integer                   :: j, r, nd(2)
        msg = 'the GPU route is not a match workflow'
        select type( other )
            type is( wf_match )
                msg = ''
                if( .not. all(self%order == other%order) )then
                    msg = 'the two routes walk the batch in other orders'
                    return
                endif
                ent%dists = other%dists
                ent%irots = other%irots
                ent%rows  = other%rows
                chk   = polar_compare_rows(real(self%rows, real64), ent)
                bound = 2._real64 * POLAR_ROW_FACTOR * POLAR_FIXTURE_ERR_CPU
                allocate(u(size(self%dists, 1), size(self%dists, 2)))
                do j = 1, size(self%order)
                    do r = 1, size(self%dists, 1)
                        u(r, j) = real(polar_keyed_u(WORKFLOW_MATCH_SEED, self%pids(self%order(j)), r), real32)
                    end do
                end do
                nd(2) = polar_draws_off(ent, self%temps(self%order), u)
                ent%dists = self%dists
                ent%irots = self%irots
                ent%rows  = self%rows
                nd(1) = polar_draws_off(ent, self%temps(self%order), u)
                write(*,'(a,es10.3,a,es10.3,a,i0,a,i0,a,i0,a,i0,a,i0)') '    rows differ by ', chk%err, ' (bound ', bound, &
                    &'), minimising rotation in ', chk%argmin_off, ', drawn rotation in ', count(self%irots /= other%irots), &
                    &' of ', chk%npairs, ' pairs; draws off their own rows: cpu ', nd(1), ', gpu ', nd(2)
                if( chk%valid_off > 0 ) msg = 'entries of other validity: '//itoa_m(chk%valid_off)
                if( .not. chk%err <= bound ) msg = msg//' rows beyond the bound'
                if( any(nd > 0) ) msg = msg//' draws off their rows'
                if( count(self%dists < POLAR_DIST_VALID) == 0 ) msg = msg//' no valid entry'
        end select
    end subroutine match_agree

    module subroutine match_kill( self )
        class(wf_match), intent(inout) :: self
        call self%tab%kill()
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

    pure function itoa_m( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa_m

end submodule mlxf_bench_workflow_match
