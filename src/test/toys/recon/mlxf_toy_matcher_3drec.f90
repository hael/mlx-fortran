!@descr: the toy driver calc_3Drec (test only): SIMPLE's reconstruction of a part, a half at a time in batches of prepared planes
! The procedures and their dummy arguments carry SIMPLE's names (scripts/toy_mirror.txt). One state: per half, a
! reconstructor is made (init_state_half_rec), the half's particles are inserted in batches of MAXIMGBATCHSZ
! (update_state_half_rec, one batch entry of the class per batch), the stored half is compressed and handed on
! (write_state_half_partial, in the place of the file of raw accumulators) and the reconstructor is released
! (kill_state_half_rec). Host code: it calls the class only.
module mlxf_toy_matcher_3drec
use, intrinsic :: iso_fortran_env, only: real32
use mlxf_test_defs,         only: MAXIMGBATCHSZ, parameters, builder, ori, rec_partial
use mlxf_toy_reconstructor, only: reconstructor
implicit none

public :: calc_3Drec, init_state_half_rec, update_state_half_rec, write_state_half_partial, kill_state_half_rec
private

contains

    ! the particles pinds(1:nptcls) of build, state 1, reconstructed per half; parts receives each half's stored
    ! numerator and density, and the message of a refusal (empty when none)
    subroutine calc_3Drec( params, build, nptcls, pinds, parts )
        type(parameters),  intent(in)    :: params
        type(builder),     intent(in)    :: build
        integer,           intent(in)    :: nptcls
        integer,           intent(in)    :: pinds(nptcls)
        type(rec_partial), intent(inout) :: parts
        type(reconstructor)  :: recvol
        integer, allocatable :: grouped(:)
        integer              :: eo, ibatch, b1, state, i
        state = 1
        if( allocated(parts%cmat) ) deallocate(parts%cmat)
        if( allocated(parts%rho) ) deallocate(parts%rho)
        allocate(parts%cmat(params%box / 2 + 1, params%box, params%box, 2), &
            &parts%rho(params%box / 2 + 1, params%box, params%box, 2))
        parts%cmat = (0._real32, 0._real32)
        parts%rho  = 0._real32
        parts%msg  = ''
        do eo = 0, 1
            grouped = pack(pinds, [(build%spproj_field(pinds(i))%eo == eo .and. &
                &build%spproj_field(pinds(i))%state == state, i = 1, nptcls)])
            call init_state_half_rec(params, build, recvol)
            if( len(recvol%message()) > 0 )then
                parts%msg = recvol%message()
                return
            endif
            do ibatch = 1, size(grouped), MAXIMGBATCHSZ
                b1 = min(size(grouped), ibatch + MAXIMGBATCHSZ - 1)
                call update_state_half_rec(state, eo, build, b1 - ibatch + 1, grouped(ibatch:b1), recvol)
            end do
            call write_state_half_partial(params, recvol, state, eo, parts)
            call kill_state_half_rec(recvol)
            if( len(parts%msg) > 0 ) return
        end do
    end subroutine calc_3Drec

    ! a reconstructor of the half: expanded accumulators of params%box on params' backend
    subroutine init_state_half_rec( params, build, recvol )
        type(parameters),    intent(in)    :: params
        type(builder),       intent(in)    :: build
        type(reconstructor), intent(inout) :: recvol
        if( .not. allocated(build%spproj_field) ) return
        call recvol%new_accumulator(params, expand=.true.)
    end subroutine init_state_half_rec

    ! the batch's particles pinds(1:nptcls) of the state and half inserted with their orientations' weights, under
    ! the point group: one batch entry of the class (on the device one submission)
    subroutine update_state_half_rec( state, eo, build, nptcls, pinds, recvol )
        integer,             intent(in)    :: state, eo
        type(builder),       intent(in)    :: build
        integer,             intent(in)    :: nptcls
        integer,             intent(in)    :: pinds(nptcls)
        type(reconstructor), intent(inout) :: recvol
        type(ori), allocatable :: os(:)
        logical,   allocatable :: keep(:)
        integer                :: i
        allocate(keep(nptcls))
        do i = 1, nptcls
            keep(i) = build%spproj_field(pinds(i))%state == state .and. build%spproj_field(pinds(i))%eo == eo
        end do
        os = pack(build%spproj_field(pinds), keep)
        if( size(os) == 0 ) return
        call recvol%insert_planes_batch(build%pgrpsyms, os, pack(build%fpls(pinds), keep), os(:)%w)
    end subroutine update_state_half_rec

    ! the half's stored numerator and density compressed and copied into parts (half eo + 1); a refusal's message
    ! into parts%msg
    subroutine write_state_half_partial( params, recvol, state, eo, parts )
        type(parameters),    intent(in)    :: params
        type(reconstructor), intent(inout) :: recvol
        integer,             intent(in)    :: state, eo
        type(rec_partial),   intent(inout) :: parts
        complex(real32), allocatable :: cmat(:,:,:)
        real(real32),    allocatable :: rho(:,:,:)
        if( state /= 1 ) return
        call recvol%compress_exp()
        call recvol%get_cmat_rho(cmat, rho)
        if( size(cmat) /= (params%box / 2 + 1) * params%box**2 )then
            parts%msg = recvol%message()
            return
        endif
        parts%cmat(:, :, :, eo + 1) = cmat
        parts%rho(:, :, :, eo + 1)  = rho
    end subroutine write_state_half_partial

    subroutine kill_state_half_rec( recvol )
        type(reconstructor), intent(inout) :: recvol
        call recvol%kill()
    end subroutine kill_state_half_rec

end module mlxf_toy_matcher_3drec
