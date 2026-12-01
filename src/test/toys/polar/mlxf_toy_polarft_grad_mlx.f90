!@descr: the toy polar calculator's continuous evaluations on MLX (glue): the resident rings and terms and the tiles of a round
! The body stands under USE_MLX; a build without MLX compiles the stub, which refuses.
submodule (mlxf_toy_polarft_calc) mlxf_toy_polarft_grad_mlx
#ifdef USE_MLX
use mlxf,                       only: mlx_array
use mlxf_test_defs,             only: POLAR_CONT_SOLVES, POLAR_CONT_TILE_GRAPH, POLAR_CONT_TILE_FUSED, &
                                      polar_cont_resident
use mlxf_toy_cartft_workspace,  only: cartft_workspace
use mlxf_toy_polarft_workspace, only: polarft_workspace
implicit none

character(len=*), parameter :: WRONG_WORK = 'polarft_calc: refused: the device state is not a polarft_workspace'
character(len=*), parameter :: WRONG_CART = 'polarft_calc: refused: the Cartesian device state is not a cartft_workspace'
character(len=*), parameter :: NOT_READY  = 'polarft_calc: refused: the references, particles and weights are not memoized'

contains

    module subroutine eval_round_mlx( self, rnd, cws, status )
        class(polarft_calc),          target, intent(inout) :: self
        type(polar_cont_round),       intent(inout)         :: rnd
        class(device_work), optional, intent(inout)         :: cws
        integer,                      intent(out)           :: status
        integer :: t0, n, tn
        logical :: all_fused
        status = 1
        if( .not. allocated(self%ws) )then
            self%msg = WRONG_WORK
            return
        endif
        if( .not. (self%l_rings .and. self%l_refs_memoized .and. self%l_weights .and. &
            &self%ptcl_gen_memo == self%ptcl_gen) )then
            self%msg = NOT_READY
            return
        endif
        n = size(rnd%iptcl)
        all_fused = rnd%fused .and. rnd%solve /= POLAR_CONT_SOLVES%joint
        rnd%used = .false.
        select type( ws => self%ws )
            type is( polarft_workspace )
                call make_current(self, ws(1), status)
                if( status /= 0 ) return
                status = 1
                t0 = 1
                do while( t0 <= n )
                    tn = POLAR_CONT_TILE_GRAPH(rnd%solve)
                    select case( rnd%solve )
                        case( POLAR_CONT_SOLVES%shift )
                            status = 1
                            if( rnd%fused ) call ws(1)%eval_shift_fused(rnd, t0, status)
                            if( status == 0 )then
                                tn = POLAR_CONT_TILE_FUSED(POLAR_CONT_SOLVES%shift)
                            else
                                all_fused = .false.
                                call ws(1)%eval_shift(rnd, t0, status)
                            endif
                        case( POLAR_CONT_SOLVES%joint )
                            call ws(1)%eval_joint(rnd, t0, status)
                        case default
                            call eval_view_tile(self, rnd, t0, cws, status)
                            if( rnd%fused .and. .not. rnd%used ) all_fused = .false.
                            if( rnd%used ) tn = POLAR_CONT_TILE_FUSED(POLAR_CONT_SOLVES%view)
                    end select
                    if( status /= 0 )then
                        if( len(ws(1)%message()) > 0 ) self%msg = ws(1)%message()
                        return
                    endif
                    t0 = t0 + tn
                end do
                rnd%used = all_fused
            class default
                self%msg = WRONG_WORK
        end select
    end subroutine eval_round_mlx

    ! the resident data of the evaluations made again when the memos or weights changed since they were made
    subroutine make_current( self, ws, status )
        class(polarft_calc),     target, intent(inout) :: self
        type(polarft_workspace),         intent(inout) :: ws
        integer,                         intent(out)   :: status
        type(polar_cont_resident) :: res
        real(real32), allocatable :: q(:,:,:)
        integer                   :: k, kk
        status = 0
        if( all(self%cont_gen == [self%ptcl_gen_memo, self%ref_gen, self%wk_gen]) ) return
        res%pftsz     =  self%pftsz
        res%nk        =  self%nk
        res%ldim      =  self%ldim(1:2)
        res%refs      => self%refs_rings
        res%ptcl      => self%ptcl_rings
        res%ctf       => self%ptcl_ctfs
        res%ft_pc     => self%ft_ptcl_ctf
        res%ft_c2     => self%ft_ctf2
        res%wterms    => self%ft_ptcl_wterms
        res%ref_terms => self%ft_ref_terms
        res%argtransf => self%argtransf
        res%wk        => self%sigma2_wk
        call ws%set_cont_data(res, status)
        if( status /= 0 )then
            self%msg = ws%message()
            return
        endif
        allocate(q(2, self%pftsz, self%nk))
        do k = self%kfromto(1), self%kfromto(2)
            kk = k - self%kfromto(1) + 1
            q(1, :, kk) = self%polar(1, k, 1:self%pftsz)
            q(2, :, kk) = self%polar(2, k, 1:self%pftsz)
        end do
        call ws%set_cont_cut(q, status)
        if( status /= 0 )then
            self%msg = ws%message()
            return
        endif
        self%cont_gen = [self%ptcl_gen_memo, self%ref_gen, self%wk_gen]
    end subroutine make_current

    ! one tile of the view solve: the sections cut from the Cartesian references of the entries' halves (state 1), by
    ! the cut kernel when the round asks for the fused form and by the graph's gather otherwise, and evaluated; rnd%used
    ! says which form cut the tile, and the tile has that form's size
    subroutine eval_view_tile( self, rnd, t0, cws, status )
        class(polarft_calc),    target, intent(inout) :: self
        type(polar_cont_round), intent(inout)         :: rnd
        integer,                intent(in)            :: t0
        class(device_work),     intent(inout)         :: cws
        integer,                intent(out)           :: status
        type(mlx_array) :: loc, gv(4), inp(3), sd(3)
        status   = 1
        rnd%used = .false.
        select type( cws )
            type is( cartft_workspace )
                select type( ws => self%ws )
                    type is( polarft_workspace )
                        if( rnd%fused )then
                            call cws%set_cut_refusal(rnd%refuse)
                            call ws(1)%cont_cut_inputs(rnd, t0, inp)
                            call cws%cut_fused(inp, view_refs(rnd, t0, POLAR_CONT_TILE_FUSED(POLAR_CONT_SOLVES%view)), &
                                &sd, status)
                            if( status == 0 )then
                                call ws(1)%eval_view_sd(rnd, t0, sd, status)
                                rnd%used = status == 0
                                if( status == 0 ) return
                            endif
                            rnd%used = .false.
                        endif
                        call ws(1)%cont_locations(rnd, t0, loc)
                        call cws%gather_batch(loc, view_refs(rnd, t0, POLAR_CONT_TILE_GRAPH(POLAR_CONT_SOLVES%view)), gv, &
                            &status)
                        if( status /= 0 )then
                            self%msg = cws%message()
                            return
                        endif
                        call ws(1)%eval_view(rnd, t0, gv, status)
                    class default
                        self%msg = WRONG_WORK
                end select
            class default
                self%msg = WRONG_CART
        end select
    end subroutine eval_view_tile

    ! the reference slot (the half's) of each entry of the tile of tn entries that starts at t0, the last padded
    function view_refs( rnd, t0, tn ) result(refs)
        type(polar_cont_round), intent(in) :: rnd
        integer,                intent(in) :: t0, tn
        integer :: refs(tn), e, idx
        do e = 1, tn
            idx     = min(t0 + e - 1, size(rnd%iptcl))
            refs(e) = merge(1, 2, rnd%ient(3, idx) == 1)
        end do
    end function view_refs

#else
implicit none

character(len=*), parameter :: NO_MLX = 'polarft_calc: refused: built without MLX'

contains

    module subroutine eval_round_mlx( self, rnd, cws, status )
        class(polarft_calc),          target, intent(inout) :: self
        type(polar_cont_round),       intent(inout)         :: rnd
        class(device_work), optional, intent(inout)         :: cws
        integer,                      intent(out)           :: status
        status   = 1
        self%msg = NO_MLX
    end subroutine eval_round_mlx

#endif
end submodule mlxf_toy_polarft_grad_mlx
