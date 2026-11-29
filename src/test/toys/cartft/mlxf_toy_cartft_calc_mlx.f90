!@descr: the toy Cartesian calculator on MLX (glue): its device state, the references, the batch's upload and the evaluations
! Each procedure resolves ws to the calculator's workspace and keeps the workspace's message with the calculator's.
! The body stands under USE_MLX; a build without MLX compiles the stubs, which refuse.
submodule (mlxf_toy_cartft_calc) mlxf_toy_cartft_calc_mlx
#ifdef USE_MLX
use mlxf_toy_cartft_workspace, only: cartft_workspace
implicit none

character(len=*), parameter :: WRONG_WORK = 'cartft_calc: refused: the device state is not a cartft_workspace'

contains

    module subroutine new_mlx( self, status )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(out)   :: status
        allocate(cartft_workspace :: self%ws, stat=status)
        if( status /= 0 )then
            self%msg = 'cartft_calc%new: the device state could not be allocated'
            return
        endif
        select type( ws => self%ws )
            type is( cartft_workspace )
                call ws%new_refs(self%box, 2 * self%nstates)
        end select
    end subroutine new_mlx

    module subroutine set_ref_mlx( self, iref, rpad, status )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: iref
        real(real32),       intent(in)    :: rpad(:,:,:)
        integer,            intent(out)   :: status
        status = 1
        select type( ws => self%ws )
            type is( cartft_workspace )
                call ws%set_ref(iref, rpad, status)
                self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine set_ref_mlx

    module subroutine upload_mlx( self, observed, transfer, table, status )
        class(cartft_calc), intent(inout) :: self
        complex(real32),    intent(in)    :: observed(:,:)
        real(real32),       intent(in)    :: transfer(:,:), table(:,:)
        integer,            intent(out)   :: status
        status = 1
        select type( ws => self%ws )
            type is( cartft_workspace )
                call ws%upload(observed, transfer, table, status)
                if( status /= 0 ) self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine upload_mlx

    module subroutine evaluate_mlx( self, ent, partials, status )
        class(cartft_calc),        intent(inout) :: self
        type(cartft_eval_entries), intent(in)    :: ent
        real(real32), allocatable, intent(out)   :: partials(:,:,:)
        integer,                   intent(out)   :: status
        status = 1
        select type( ws => self%ws )
            type is( cartft_workspace )
                call ws%evaluate(ent, partials, status)
                if( status /= 0 ) self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine evaluate_mlx

    module subroutine predict_mlx( self, ent, hk, values, status )
        class(cartft_calc),           intent(inout) :: self
        type(cartft_eval_entries),    intent(in)    :: ent
        real(real32),                 intent(in)    :: hk(:,:)
        complex(real32), allocatable, intent(out)   :: values(:)
        integer,                      intent(out)   :: status
        status = 1
        select type( ws => self%ws )
            type is( cartft_workspace )
                call ws%predict(ent, hk, values, status)
                if( status /= 0 ) self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine predict_mlx

    module subroutine set_eval_tile_mlx( self, tile, blocks )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: tile, blocks
        select type( ws => self%ws )
            type is( cartft_workspace )
                call ws%set_tile(tile, blocks)
                self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine set_eval_tile_mlx

    pure module function eval_form_mlx( self ) result(form)
        class(cartft_calc), intent(in) :: self
        integer :: form
        form = 0
        if( .not. allocated(self%ws) ) return
        select type( ws => self%ws )
            type is( cartft_workspace )
                form = ws%get_form()
        end select
    end function eval_form_mlx

    pure module function eval_counts_mlx( self ) result(c)
        class(cartft_calc), intent(in) :: self
        integer(int64) :: c(2)
        c = 0_int64
        if( .not. allocated(self%ws) ) return
        select type( ws => self%ws )
            type is( cartft_workspace )
                c = ws%get_counts()
        end select
    end function eval_counts_mlx

    pure module function eval_seconds_mlx( self ) result(t)
        class(cartft_calc), intent(in) :: self
        real(real64) :: t(3)
        t = 0._real64
        if( .not. allocated(self%ws) ) return
        select type( ws => self%ws )
            type is( cartft_workspace )
                t = ws%get_seconds()
        end select
    end function eval_seconds_mlx

    module subroutine set_eval_form_mlx( self, form, refuse )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: form
        logical, optional,  intent(in)    :: refuse
        select type( ws => self%ws )
            type is( cartft_workspace )
                call ws%set_form(form, refuse=refuse)
                self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine set_eval_form_mlx

    module subroutine set_eval_kernel_mlx( self, tg, quantum, partials, compensated )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: tg, quantum, partials
        logical,            intent(in)    :: compensated
        select type( ws => self%ws )
            type is( cartft_workspace )
                call ws%set_kernel(tg, quantum, partials, compensated)
                self%msg = ws%message()
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine set_eval_kernel_mlx

    pure module function eval_kernels_mlx( self ) result(k)
        class(cartft_calc), intent(in) :: self
        real(real64) :: k(2)
        k = 0._real64
        if( .not. allocated(self%ws) ) return
        select type( ws => self%ws )
            type is( cartft_workspace )
                k = ws%get_kernels()
        end select
    end function eval_kernels_mlx

#else
implicit none

character(len=*), parameter :: NO_MLX = 'cartft_calc: refused: built without MLX'

contains

    module subroutine new_mlx( self, status )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(out)   :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine new_mlx

    module subroutine set_ref_mlx( self, iref, rpad, status )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: iref
        real(real32),       intent(in)    :: rpad(:,:,:)
        integer,            intent(out)   :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine set_ref_mlx

    module subroutine upload_mlx( self, observed, transfer, table, status )
        class(cartft_calc), intent(inout) :: self
        complex(real32),    intent(in)    :: observed(:,:)
        real(real32),       intent(in)    :: transfer(:,:), table(:,:)
        integer,            intent(out)   :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine upload_mlx

    module subroutine evaluate_mlx( self, ent, partials, status )
        class(cartft_calc),        intent(inout) :: self
        type(cartft_eval_entries), intent(in)    :: ent
        real(real32), allocatable, intent(out)   :: partials(:,:,:)
        integer,                   intent(out)   :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine evaluate_mlx

    module subroutine predict_mlx( self, ent, hk, values, status )
        class(cartft_calc),           intent(inout) :: self
        type(cartft_eval_entries),    intent(in)    :: ent
        real(real32),                 intent(in)    :: hk(:,:)
        complex(real32), allocatable, intent(out)   :: values(:)
        integer,                      intent(out)   :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine predict_mlx

    module subroutine set_eval_tile_mlx( self, tile, blocks )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: tile, blocks
        self%msg = NO_MLX
    end subroutine set_eval_tile_mlx

    pure module function eval_counts_mlx( self ) result(c)
        class(cartft_calc), intent(in) :: self
        integer(int64) :: c(2)
        c = 0_int64
    end function eval_counts_mlx

    pure module function eval_seconds_mlx( self ) result(t)
        class(cartft_calc), intent(in) :: self
        real(real64) :: t(3)
        t = 0._real64
    end function eval_seconds_mlx

    module subroutine set_eval_form_mlx( self, form, refuse )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: form
        logical, optional,  intent(in)    :: refuse
        self%msg = NO_MLX
    end subroutine set_eval_form_mlx

    module subroutine set_eval_kernel_mlx( self, tg, quantum, partials, compensated )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: tg, quantum, partials
        logical,            intent(in)    :: compensated
        self%msg = NO_MLX
    end subroutine set_eval_kernel_mlx

    pure module function eval_kernels_mlx( self ) result(k)
        class(cartft_calc), intent(in) :: self
        real(real64) :: k(2)
        k = 0._real64
    end function eval_kernels_mlx

    pure module function eval_form_mlx( self ) result(form)
        class(cartft_calc), intent(in) :: self
        integer :: form
        form = 0
    end function eval_form_mlx

#endif
end submodule mlxf_toy_cartft_calc_mlx
