!@descr: the polar workspace's shift maps: a map's grid, its checks and its release; the rows of shifted particles are its resident data
! A map is a grid of shifts (radii and directions) over a band of shells. Its resident data and its scoring are the
! rows of shifted particles' (their own submodule); here are what every map needs before them: the checks of a
! map's specification and of a block of pairs, the area of a cell, the release of a map, and the maps' clock.
submodule (mlxf_toy_polarft_workspace) mlxf_toy_polarft_workspace_shiftmap
use, intrinsic :: iso_fortran_env, only: int64
use mlxf_test_defs,                only: POLARFT_MAP_FORMS, polar_map_results
implicit none

contains

    module subroutine polarft_workspace_prepare_maps( self, spec, ft_ref_terms, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_spec),   intent(in)    :: spec
        complex(real32),          intent(in)    :: ft_ref_terms(:,:,:)
        integer,                  intent(out)   :: status
        integer :: im
        status = 1
        if( spec%imap < 1 .or. spec%imap > NSHIFTMAPS )then
            self%msg = 'polarft_workspace%prepare_maps: no such shift map'
            return
        endif
        im = spec%imap
        ! the previous map goes first: a refused or failed preparation leaves no map, the scoring intact
        call polarft_workspace_drop_map(self, im)
        call check_map_spec(spec, shape(ft_ref_terms), self%msg)
        if( len(self%msg) > 0 ) return
        ! the grid here, the rows' resident data in their own submodule
        self%maps(im)%pftsz  = size(ft_ref_terms, 2) - 1
        self%maps(im)%nrots  = 2 * self%maps(im)%pftsz
        self%maps(im)%nrefs  = size(ft_ref_terms, 3)
        self%maps(im)%nkb    = spec%kstop - spec%kfrom + 1
        self%maps(im)%nrho   = size(spec%rho)
        self%maps(im)%nalpha = spec%nalpha
        self%maps(im)%rho    = spec%rho
        self%maps(im)%area   = cell_areas(spec%rho, spec%nalpha)
        call prepare_rows(self, spec, ft_ref_terms, status)
        if( status /= 0 )then
            call polarft_workspace_drop_map(self, im)
            status = 1
            return
        endif
        self%maps(im)%ready = .true.
    end subroutine polarft_workspace_prepare_maps

    ! the reason a map cannot be prepared from memos of shapes shpr and shpr2, or an empty string
    subroutine check_map_spec( spec, shpr, msg )
        type(polarft_map_spec),        intent(in)  :: spec
        integer,                       intent(in)  :: shpr(3)
        character(len=:), allocatable, intent(out) :: msg
        msg = ''
        if( shpr(2) < 3 .or. mod(shpr(2), 2) /= 1 .or. shpr(3) < 1 .or. shpr(1) < 2 .or. mod(shpr(1), 2) /= 0 )then
            msg = 'polarft_workspace%prepare_maps: refused: the reference memos are not (2nk, pftsz+1, references)'
        else if( spec%form /= POLARFT_MAP_FORMS%rows )then
            msg = 'polarft_workspace%prepare_maps: refused: the workspace''s maps are the rows of shifted particles'
        else if( spec%box < 2 .or. spec%nalpha < 1 .or. spec%kfrom < 1 )then
            msg = 'polarft_workspace%prepare_maps: the grid needs a box, a first shell and a direction'
        else if( spec%kstop < spec%kfrom .or. spec%kstop - spec%kfrom + 1 > shpr(1) / 2 )then
            msg = 'polarft_workspace%prepare_maps: the band must lie in the references'' shells'
        else if( .not. allocated(spec%rho) .or. .not. allocated(spec%weights) )then
            msg = 'polarft_workspace%prepare_maps: the grid lacks its radii or the band its weights'
        endif
        if( len(msg) > 0 ) return
        if( size(spec%rho) < 1 .or. size(spec%weights) /= spec%kstop - spec%kfrom + 1 )then
            msg = 'polarft_workspace%prepare_maps: the grid needs a radius and one weight per band shell'
        else if( any(spec%rho < 0._real64) )then
            msg = 'polarft_workspace%prepare_maps: the radii are not negative'
        else if( size(spec%rho) > 1 )then
            if( any(spec%rho(2:) <= spec%rho(:size(spec%rho)-1)) ) &
                &msg = 'polarft_workspace%prepare_maps: the radii ascend strictly'
        endif
    end subroutine check_map_spec

    ! the translation area of one cell at each radius: the ring between the midpoints to the neighbouring radii
    ! (the edges half a step beyond the smallest and the largest, never below zero) over the directions; the
    ! radii are ascending
    pure function cell_areas( rho, nalpha ) result(area)
        real(real64), intent(in) :: rho(:)
        integer,      intent(in) :: nalpha
        real(real64) :: area(size(rho))
        real(real64) :: lo(size(rho)), hi(size(rho))
        integer      :: nr
        nr = size(rho)
        if( nr == 1 )then
            lo(1) = max(0._real64, rho(1) - 0.5_real64 * max(rho(1), 1._real64))
            hi(1) = rho(1) + 0.5_real64 * max(rho(1), 1._real64)
        else
            lo(1)    = max(0._real64, rho(1) - 0.5_real64 * (rho(2) - rho(1)))
            lo(2:nr) = 0.5_real64 * (rho(1:nr-1) + rho(2:nr))
            hi(1:nr-1) = lo(2:nr)
            hi(nr)     = rho(nr) + 0.5_real64 * (rho(nr) - rho(nr-1))
        endif
        area = acos(-1._real64) * (hi * hi - lo * lo) / real(nalpha, real64)
    end function cell_areas

    module subroutine polarft_workspace_drop_map( self, imap )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: imap
        call drop_rows(self, imap)
        if( allocated(self%maps(imap)%rho) ) deallocate(self%maps(imap)%rho)
        if( allocated(self%maps(imap)%area) ) deallocate(self%maps(imap)%area)
        self%maps(imap)%ready  = .false.
        self%maps(imap)%pftsz  = 0
        self%maps(imap)%nrots  = 0
        self%maps(imap)%nrefs  = 0
        self%maps(imap)%nkb    = 0
        self%maps(imap)%nrho   = 0
        self%maps(imap)%nalpha = 0
    end subroutine polarft_workspace_drop_map

    module subroutine kill_maps( self )
        class(polarft_workspace), intent(inout) :: self
        integer :: imap
        do imap = 1, NSHIFTMAPS
            call polarft_workspace_drop_map(self, imap)
        end do
    end subroutine kill_maps

    pure module function map_seconds( self ) result(t)
        class(polarft_workspace), intent(in) :: self
        real(real64) :: t(4)
        t = self%mstage_s
    end function map_seconds

    module function map_clock() result(t)
        real(real64)   :: t
        integer(int64) :: count, rate
        call system_clock(count, rate)
        t = real(count, real64) / real(rate, real64)
    end function map_clock

    module subroutine polarft_workspace_score_maps( self, mblk, ft_ctf2, ft_ptcl_ctf, res )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_block),  intent(in)    :: mblk
        complex(real32),          intent(in)    :: ft_ctf2(:,:,:), ft_ptcl_ctf(:,:,:)
        type(polar_map_results),  intent(out)   :: res
        call check_map_block(self, mblk, shape(ft_ctf2), shape(ft_ptcl_ctf), self%msg)
        if( len(self%msg) > 0 ) return
        call score_rows(self, mblk, ft_ctf2, ft_ptcl_ctf, res)
    end subroutine polarft_workspace_score_maps

    ! the reason a block of maps cannot be scored against memos of shapes shp2 and shpx, or an empty string
    subroutine check_map_block( self, mblk, shp2, shpx, msg )
        class(polarft_workspace),      intent(in)  :: self
        type(polarft_map_block),       intent(in)  :: mblk
        integer,                       intent(in)  :: shp2(3), shpx(3)
        character(len=:), allocatable, intent(out) :: msg
        integer :: nb, ncand, n1, im
        msg = ''
        if( mblk%imap < 1 .or. mblk%imap > NSHIFTMAPS )then
            msg = 'polarft_workspace%score_maps: refused: no such shift map'
            return
        endif
        im = mblk%imap
        if( .not. self%maps(im)%ready )then
            msg = 'polarft_workspace%score_maps: refused: no prepared maps'
        else if( .not. allocated(mblk%islots) .or. .not. allocated(mblk%cands) .or. .not. allocated(mblk%ptclpow) &
            &.or. .not. allocated(mblk%temps) .or. (mblk%widths .and. .not. allocated(mblk%temps_phys)) )then
            msg = 'polarft_workspace%score_maps: refused: the block lacks an input'
        else if( mblk%prior_w < 0._real64 )then
            msg = 'polarft_workspace%score_maps: refused: the prior''s weight is not negative'
        endif
        if( len(msg) > 0 ) return
        nb    = size(mblk%islots)
        ncand = size(mblk%cands, 1)
        n1    = self%maps(im)%pftsz + 1
        if( nb < 1 .or. ncand < 1 .or. size(mblk%cands, 2) /= nb .or. shp2(1) /= n1 .or. &
            &shp2(2) < self%maps(im)%nkb .or. any(shpx /= shp2) .or. size(mblk%ptclpow) /= nb .or. &
            &any(shape(mblk%temps) /= [ncand, nb]) )then
            msg = 'polarft_workspace%score_maps: refused: the block''s shapes do not match the prepared map'
        else if( any(mblk%islots < 1 .or. mblk%islots > shp2(3)) )then
            msg = 'polarft_workspace%score_maps: refused: a particle of the block is outside the batch'
        else if( any(.not. (mblk%ptclpow > 0._real64)) )then
            msg = 'polarft_workspace%score_maps: refused: a particle''s weighted square sum is not positive'
        else if( any(mblk%cands < 1 .or. mblk%cands > self%maps(im)%nrefs) )then
            msg = 'polarft_workspace%score_maps: refused: a candidate is not among the prepared references'
        endif
        if( len(msg) > 0 ) return
        if( mblk%widths )then
            if( any(shape(mblk%temps_phys) /= [ncand, nb]) )then
                msg = 'polarft_workspace%score_maps: refused: the block''s shapes do not match the prepared map'
                return
            endif
        endif
        if( allocated(mblk%width_cutoff) )then
            if( any(shape(mblk%width_cutoff) /= shape(mblk%cands)) ) &
                &msg = 'polarft_workspace%score_maps: refused: width cutoffs must match the candidate lists'
        endif
    end subroutine check_map_block

end submodule mlxf_toy_polarft_workspace_shiftmap
