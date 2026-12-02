!@descr: the workflow benchmark's insert workflow: a part's planes inserted per half as calc_3Drec inserts them (gathered, inserted per batch, compressed, density corrected), on the host route or the device's pull
! The planes are the insertion fixture's seeded cases, one per batch of the size (seed WORKFLOW_INSERT_SEED + batch),
! made once: they stand for the images SIMPLE reads and prepares. Plane i of the size is in the even half when i is
! odd, state 1, with the case's weight, under the identity point group. Per half, in calc_3Drec's order: the
! planes' preparation (each batch's orientations and planes gathered, as update_state_half_rec hands them on),
! init_state_half_rec and insert_planes_batch per batch, write_state_half_partial (compress_exp and the copy of the
! stored half), sampl_dens_correct with the copy of the corrected half, kill_state_half_rec.
submodule (mlxf_bench_workflow) mlxf_bench_workflow_insert
use, intrinsic :: iso_fortran_env, only: int32, real32
use mlxf,                       only: mlx_synchronize
use mlxf_test_defs,             only: MAXIMGBATCHSZ, REC_FORMS, REC_PULL_TILE, WORKFLOW_INSERT_SEED, &
                                      WORKFLOW_REF_INSERT, WORKFLOW_REF_INSERT_BOX, probe_case
use mlxf_oracle_insert_fixture, only: seeded_case, pack_planes
use mlxf_toy_matcher_3drec,     only: init_state_half_rec, write_state_half_partial, kill_state_half_rec
use mlxf_test_utils,            only: digest_bits
implicit none

! the steps of a half, in order; a stage is a step of a half
integer, parameter :: NSTEP = 4

character(len=*), parameter :: STEPS(4) = [character(len=24) :: 'prep_planes', 'insert_planes_batch', 'compress_exp', &
    &'sampl_dens_correct']

contains

    module subroutine insert_prepare( self, cfg, msg )
        class(wf_insert),              intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
        type(probe_case)               :: cs
        type(fplane_type), allocatable :: fp(:)
        integer                        :: n, npart, b, g0, g1, g, i, h, nb
        msg = ''
        n     = cfg%ws%box
        npart = cfg%hi - cfg%lo + 1
        if( npart < 1 )then
            msg = 'the insert workflow: a part without planes'
            return
        endif
        self%params = parameters(box=n, nthr=cfg%nthr, l_mlx=cfg%l_gpu)
        if( allocated(self%build%spproj_field) ) deallocate(self%build%spproj_field)
        if( allocated(self%build%fpls) ) deallocate(self%build%fpls)
        allocate(self%build%spproj_field(npart), self%build%fpls(npart))
        self%build%pgrpsyms%nsym = 1
        if( allocated(self%build%pgrpsyms%rmats) ) deallocate(self%build%pgrpsyms%rmats)
        allocate(self%build%pgrpsyms%rmats(3, 3, 1), source=0._real32)
        self%build%pgrpsyms%rmats(1, 1, 1) = 1._real32
        self%build%pgrpsyms%rmats(2, 2, 1) = 1._real32
        self%build%pgrpsyms%rmats(3, 3, 1) = 1._real32
        ! the size's batches that hold the part's planes, each its own seeded case
        do b = (cfg%lo - 1) / cfg%ws%batch + 1, (cfg%hi - 1) / cfg%ws%batch + 1
            g0 = (b - 1) * cfg%ws%batch + 1
            g1 = min(cfg%ws%nwork, b * cfg%ws%batch)
            cs = seeded_case('insert workflow', n, g1 - g0 + 1, .false., seed=WORKFLOW_INSERT_SEED + b)
            fp = pack_planes(cs)
            do g = max(g0, cfg%lo), min(g1, cfg%hi)
                i = g - cfg%lo + 1
                self%build%spproj_field(i)%rmat  = cs%rot(:, :, g - g0 + 1)
                self%build%spproj_field(i)%state = 1
                self%build%spproj_field(i)%eo    = mod(g - 1, 2)
                self%build%spproj_field(i)%w     = cs%omega(g - g0 + 1)
                self%build%fpls(i)               = fp(g - g0 + 1)
            end do
        end do
        ! each half's planes in the part's order, as calc_3Drec groups them, and its batches
        if( allocated(self%half) ) deallocate(self%half)
        if( allocated(self%nhalf) ) deallocate(self%nhalf)
        allocate(self%half(npart, 2), self%nhalf(2))
        self%half  = 0
        self%nhalf = 0
        do i = 1, npart
            h = self%build%spproj_field(i)%eo + 1
            self%nhalf(h) = self%nhalf(h) + 1
            self%half(self%nhalf(h), h) = i
        end do
        do h = 1, 2
            self%nbatch(h) = (self%nhalf(h) + MAXIMGBATCHSZ - 1) / MAXIMGBATCHSZ
        end do
        nb = max(1, maxval(self%nbatch))
        if( allocated(self%batches) ) deallocate(self%batches)
        allocate(self%batches(nb, 2))
        if( allocated(self%slabs) ) deallocate(self%slabs)
        allocate(self%slabs(2, nb, 2), source=0)
        if( allocated(self%parts%cmat) ) deallocate(self%parts%cmat)
        if( allocated(self%parts%rho) ) deallocate(self%parts%rho)
        if( allocated(self%corr%cmat) ) deallocate(self%corr%cmat)
        if( allocated(self%corr%rho) ) deallocate(self%corr%rho)
        allocate(self%parts%cmat(n / 2 + 1, n, n, 2), self%parts%rho(n / 2 + 1, n, n, 2), &
            &self%corr%cmat(n / 2 + 1, n, n, 2), self%corr%rho(n / 2 + 1, n, n, 2))
        self%parts%cmat = (0._real32, 0._real32)
        self%parts%rho  = 0._real32
        self%corr%cmat  = (0._real32, 0._real32)
        self%corr%rho   = 0._real32
        self%parts%msg  = ''
        self%corr%msg   = ''
    end subroutine insert_prepare

    pure module integer function insert_nstages( self )
        class(wf_insert), intent(in) :: self
        insert_nstages = 2 * NSTEP
    end function insert_nstages

    ! stage k is step mod(k - 1, NSTEP) + 1 of the even half, then of the odd one; the halves' steps share a name
    module function insert_stage_name( self, k ) result(s)
        class(wf_insert), intent(in) :: self
        integer,          intent(in) :: k
        character(len=:), allocatable :: s
        s = trim(STEPS(mod(k - 1, NSTEP) + 1))
    end function insert_stage_name

    module subroutine insert_stage( self, cfg, k )
        class(wf_insert),   intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
        complex(real32), allocatable :: cmat(:,:,:)
        real(real32),    allocatable :: rho(:,:,:)
        integer                      :: h, b, i0, i1
        if( len(self%msg) > 0 ) return
        h = (k - 1) / NSTEP + 1
        select case( mod(k - 1, NSTEP) + 1 )
            case( 1 )
                ! the planes' preparation: each batch's orientations and planes gathered from the part's
                do b = 1, self%nbatch(h)
                    i0 = (b - 1) * MAXIMGBATCHSZ + 1
                    i1 = min(self%nhalf(h), b * MAXIMGBATCHSZ)
                    self%batches(b, h)%os   = self%build%spproj_field(self%half(i0:i1, h))
                    self%batches(b, h)%fpls = self%build%fpls(self%half(i0:i1, h))
                end do
            case( 2 )
                call init_state_half_rec(self%params, self%build, self%recs(h))
                if( cfg%l_gpu ) call self%recs(h)%set_insert_form(REC_FORMS%pull, tile=REC_PULL_TILE)
                do b = 1, self%nbatch(h)
                    call self%recs(h)%insert_planes_batch(self%build%pgrpsyms, self%batches(b, h)%os, &
                        &self%batches(b, h)%fpls, self%batches(b, h)%os(:)%w, nslabs=self%slabs(1, b, h), &
                        &axis=self%slabs(2, b, h))
                end do
                if( len(self%recs(h)%message()) > 0 ) self%msg = 'insert: '//self%recs(h)%message()
            case( 3 )
                call write_state_half_partial(self%params, self%recs(h), 1, h - 1, self%parts)
                if( len(self%parts%msg) > 0 ) self%msg = 'insert: '//self%parts%msg
            case default
                call self%recs(h)%sampl_dens_correct()
                call self%recs(h)%get_cmat_rho(cmat, rho)
                if( size(cmat) == size(self%corr%cmat(:,:,:, h)) )then
                    self%corr%cmat(:,:,:, h) = cmat
                    self%corr%rho(:,:,:, h)  = rho
                else
                    self%msg = 'insert: sampl_dens_correct: '//self%recs(h)%message()
                endif
                call kill_state_half_rec(self%recs(h))
        end select
    end subroutine insert_stage

    ! the device's submitted batches complete (the host route's work is complete when its calls return)
    module subroutine insert_settle( self, cfg )
        class(wf_insert),   intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        if( cfg%l_gpu ) call mlx_synchronize()
    end subroutine insert_settle

    module subroutine insert_units( self, cfg, n, unit )
        class(wf_insert),              intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
        n    = real(cfg%hi - cfg%lo + 1, real64) * real(self%build%pgrpsyms%nsym, real64)
        unit = 'plane copies'
    end subroutine insert_units

    module subroutine insert_context( self, cfg, rec )
        class(wf_insert),   intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
        character(len=:), allocatable :: s
        integer(int64)                :: hd
        real(real64)                  :: copies
        character(len=32)             :: b
        integer                       :: h, ib
        if( cfg%l_gpu )then
            call rec%add('forms', 'insertion: the pull (8 x 8 x 8 voxels per threadgroup); compression, correction: '// &
                &'graphs')
        else
            call rec%add('forms', 'host route: SIMPLE''s order in single precision; a batch by slabs of the lattice, one '// &
                &'owner each, or plane by plane with the colours of h lines, by SIMPLE''s slab rule')
            do h = 1, 2
                s = ''
                do ib = 1, self%nbatch(h)
                    s = s//' '//itoa_l(self%slabs(1, ib, h))//'/'//itoa_l(self%slabs(2, ib, h))
                end do
                call rec%add('slabs '//trim(merge('even', 'odd ', h == 1)), 'per batch, slabs/axis (0/0: plane by '// &
                    &'plane):'//s)
            end do
        endif
        call rec%add('batch', itoa_l(MAXIMGBATCHSZ)//' planes')
        call rec%add('halves', itoa_l(self%nhalf(1))//' even, '//itoa_l(self%nhalf(2))//' odd planes')
        call rec%add('point group', 'identity ('//itoa_l(self%build%pgrpsyms%nsym)//' operator)')
        copies = real(cfg%hi - cfg%lo + 1, real64) * real(self%build%pgrpsyms%nsym, real64)
        if( cfg%ws%box == WORKFLOW_REF_INSERT_BOX )then
            write(b, '(es14.6)') WORKFLOW_REF_INSERT
            call rec%add('reference insert_planes_batch', trim(adjustl(b))//' thread-seconds per plane copy')
        endif
        write(b, '(es14.6)') copies
        call rec%add('units insert_planes_batch', trim(adjustl(b))//' plane copies')
        hd = 0_int64
        call digest_bits(hd, transfer(self%corr%cmat, 0_int32, 2 * size(self%corr%cmat)))
        call digest_bits(hd, transfer(self%corr%rho, 0_int32, size(self%corr%rho)))
        write(b, '(z16.16)') hd
        call rec%add('digest corrected', trim(b))
    end subroutine insert_context

    ! the stored halves of the two routes are the same bits (the pull reproduces the host route's sums), and so are
    ! the corrected halves (the same quotient of the same bits)
    module subroutine insert_agree( self, other, msg )
        class(wf_insert),              intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
        integer :: nd(2)
        msg = 'the GPU route is not an insert workflow'
        select type( other )
            type is( wf_insert )
                nd(1) = count(transfer(self%parts%cmat, 0_int32, 2 * size(self%parts%cmat)) /= &
                    &transfer(other%parts%cmat, 0_int32, 2 * size(other%parts%cmat))) + &
                    &count(transfer(self%parts%rho, 0_int32, size(self%parts%rho)) /= &
                    &transfer(other%parts%rho, 0_int32, size(other%parts%rho)))
                nd(2) = count(transfer(self%corr%cmat, 0_int32, 2 * size(self%corr%cmat)) /= &
                    &transfer(other%corr%cmat, 0_int32, 2 * size(other%corr%cmat))) + &
                    &count(transfer(self%corr%rho, 0_int32, size(self%corr%rho)) /= &
                    &transfer(other%corr%rho, 0_int32, size(other%corr%rho)))
                write(*,'(a,i0,a,i0,a,i0)') '    words whose bits differ: stored halves ', nd(1), ', corrected halves ', &
                    &nd(2), ', of ', 3 * size(self%parts%rho)
                msg = ''
                if( nd(1) > 0 ) msg = 'the stored halves differ in '//itoa_l(nd(1))//' words'
                if( nd(2) > 0 ) msg = msg//' the corrected halves differ in '//itoa_l(nd(2))//' words'
        end select
    end subroutine insert_agree

    module subroutine insert_kill( self )
        class(wf_insert), intent(inout) :: self
        call self%recs(1)%kill()
        call self%recs(2)%kill()
        if( allocated(self%batches) ) deallocate(self%batches)
        if( allocated(self%half) ) deallocate(self%half)
        if( allocated(self%nhalf) ) deallocate(self%nhalf)
        if( allocated(self%build%spproj_field) ) deallocate(self%build%spproj_field)
        if( allocated(self%build%fpls) ) deallocate(self%build%fpls)
    end subroutine insert_kill

    pure function itoa_l( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa_l

end submodule mlxf_bench_workflow_insert
