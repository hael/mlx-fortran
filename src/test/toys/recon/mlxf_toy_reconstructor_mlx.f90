!@descr: the toy reconstructor on MLX (glue): its device state, the batches handed to the workspace, the stored half and the copies to the host
! Each glue procedure resolves ws to the reconstructor's workspace and hands it host arrays; the workspace's form of
! the insertion is the graph form. The body stands under USE_MLX; a build without MLX compiles the stubs, which
! refuse.
submodule (mlxf_toy_reconstructor) mlxf_toy_reconstructor_mlx
#ifdef USE_MLX
use mlxf,                             only: mlx_default_device, MLX_DEVICES
use mlxf_test_defs,                   only: REC_FORMS, REC_PULL_TILE
use mlxf_toy_reconstructor_workspace, only: reconstructor_workspace
implicit none

character(len=*), parameter :: WRONG_WORK = 'reconstructor: refused: the device state is not a reconstructor_workspace'

contains

    module subroutine new_accumulator_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
        type(reconstructor_workspace), allocatable :: ws
        allocate(ws, stat=status)
        if( status /= 0 )then
            self%msg = 'reconstructor%new_accumulator: the device state could not be allocated'
            return
        endif
        call ws%new(self%box, self%coef)
        call move_alloc(ws, self%ws)
        call set_insert_form_mlx(self, REC_FORMS%auto, REC_PULL_TILE)
    end subroutine new_accumulator_mlx

    module subroutine wait_exp_mlx( self )
        class(reconstructor), intent(inout) :: self
        select type( ws => self%ws )
            type is( reconstructor_workspace )
                call ws%wait()
                self%nwaits   = ws%nwaits
                self%nkernels = ws%nkernels
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine wait_exp_mlx

    ! auto: the pull on the GPU, the graph form on the CPU (the pull is a GPU kernel)
    module subroutine set_insert_form_mlx( self, form, tile, refuse )
        class(reconstructor), intent(inout) :: self
        integer,              intent(in)    :: form, tile(3)
        logical, optional,    intent(in)    :: refuse
        integer :: f
        logical :: on_gpu
        on_gpu = mlx_default_device() == MLX_DEVICES%gpu
        f      = form
        if( f == REC_FORMS%auto )then
            f = REC_FORMS%graph
            if( on_gpu ) f = REC_FORMS%pull
        endif
        if( f /= REC_FORMS%graph .and. .not. on_gpu )then
            self%msg = 'reconstructor%set_insert_form: refused: the pull and the null insertion run on the GPU'
            return
        endif
        select type( ws => self%ws )
            type is( reconstructor_workspace )
                call ws%set_form(f, tile, refuse=refuse)
                self%nkernels = ws%nkernels
                if( len(ws%message()) > 0 ) self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine set_insert_form_mlx

    module subroutine reset_exp_mlx( self )
        class(reconstructor), intent(inout) :: self
        select type( ws => self%ws )
            type is( reconstructor_workspace )
                call ws%reset()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine reset_exp_mlx

    module subroutine insert_planes_batch_mlx( self, cpl, qpl, rows, wts )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(in)    :: cpl(:,:,:)
        real(real32),         intent(in)    :: qpl(:,:,:), rows(:,:,:), wts(:)
        select type( ws => self%ws )
            type is( reconstructor_workspace )
                select case( ws%form )
                    case( REC_FORMS%pull )
                        call ws%insert_pull(cpl, qpl, rows, wts)
                    case( REC_FORMS%null )
                        call ws%insert_null(cpl, qpl, rows, wts)
                    case default
                        call ws%insert_graph(cpl, qpl, rows, wts)
                end select
                self%nwaits   = ws%nwaits
                self%nkernels = ws%nkernels
                if( len(ws%message()) > 0 ) self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine insert_planes_batch_mlx

    module subroutine compress_exp_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
        status = 1
        select type( ws => self%ws )
            type is( reconstructor_workspace )
                call ws%compress()
                self%nwaits   = ws%nwaits
                self%nkernels = ws%nkernels
                if( ws%l_packed )then
                    status = 0
                else
                    self%msg = ws%message()
                endif
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine compress_exp_mlx

    module subroutine sampl_dens_correct_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
        status = 1
        select type( ws => self%ws )
            type is( reconstructor_workspace )
                call ws%correct()
                status = 0
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine sampl_dens_correct_mlx

    module subroutine get_cmat_rho_mlx( self, cmat, rho, status )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(inout) :: cmat(:,:,:)
        real(real32),         intent(inout) :: rho(:,:,:)
        integer,              intent(out)   :: status
        status = 1
        select type( ws => self%ws )
            type is( reconstructor_workspace )
                call ws%copy_packed(cmat, rho, status)
                self%nwaits   = ws%nwaits
                self%nkernels = ws%nkernels
                if( status /= 0 ) self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine get_cmat_rho_mlx

    module subroutine get_exp_mlx( self, cmat_exp, rho_exp, status )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(inout) :: cmat_exp(:,:,:)
        real(real32),         intent(inout) :: rho_exp(:,:,:)
        integer,              intent(out)   :: status
        status = 1
        select type( ws => self%ws )
            type is( reconstructor_workspace )
                call ws%copy_exp(cmat_exp, rho_exp, status)
                self%nwaits   = ws%nwaits
                self%nkernels = ws%nkernels
                if( status /= 0 ) self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine get_exp_mlx

#else
implicit none

character(len=*), parameter :: NO_MLX = 'reconstructor: refused: built without MLX'

contains

    module subroutine wait_exp_mlx( self )
        class(reconstructor), intent(inout) :: self
        self%msg = NO_MLX
    end subroutine wait_exp_mlx

    module subroutine set_insert_form_mlx( self, form, tile, refuse )
        class(reconstructor), intent(inout) :: self
        integer,              intent(in)    :: form, tile(3)
        logical, optional,    intent(in)    :: refuse
        self%msg = NO_MLX
    end subroutine set_insert_form_mlx

    module subroutine new_accumulator_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine new_accumulator_mlx

    module subroutine reset_exp_mlx( self )
        class(reconstructor), intent(inout) :: self
        self%msg = NO_MLX
    end subroutine reset_exp_mlx

    module subroutine insert_planes_batch_mlx( self, cpl, qpl, rows, wts )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(in)    :: cpl(:,:,:)
        real(real32),         intent(in)    :: qpl(:,:,:), rows(:,:,:), wts(:)
        self%msg = NO_MLX
    end subroutine insert_planes_batch_mlx

    module subroutine compress_exp_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine compress_exp_mlx

    module subroutine sampl_dens_correct_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine sampl_dens_correct_mlx

    module subroutine get_cmat_rho_mlx( self, cmat, rho, status )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(inout) :: cmat(:,:,:)
        real(real32),         intent(inout) :: rho(:,:,:)
        integer,              intent(out)   :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine get_cmat_rho_mlx

    module subroutine get_exp_mlx( self, cmat_exp, rho_exp, status )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(inout) :: cmat_exp(:,:,:)
        real(real32),         intent(inout) :: rho_exp(:,:,:)
        integer,              intent(out)   :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine get_exp_mlx

#endif
end submodule mlxf_toy_reconstructor_mlx
