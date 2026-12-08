!@descr: the polar workspace's lifecycle: reference memos validated and prepared as resident tiles with their tail, teardown
submodule (mlxf_toy_polarft_workspace) mlxf_toy_polarft_workspace_lifecycle
use mlxf,           only: mlx_from_checked, mlx_to, mlx_eval, mlx_compile, mlx_zeros, mlx_slice, mlx_slice_update, &
                          mlx_concatenate, mlx_fft, mlx_rfft, mlx_permute, mlx_last_error, reshape, conjg, real, aimag, &
                          MLX_DTYPES
use mlxf_test_defs, only: OBJFUN_CC
implicit none

! what new says when the device refuses the reference tiles, before MLX's own message
character(len=*), parameter :: UPLOAD_REFUSED = 'polarft_workspace%new: the reference tiles could not be uploaded: '

contains

    module subroutine polarft_workspace_new( self, spec, ft_ref_terms, status, refuse )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_tile_spec),  intent(in)    :: spec
        complex(real32),          intent(in)    :: ft_ref_terms(:,:,:)
        integer,                  intent(out)   :: status
        logical,        optional, intent(in)    :: refuse
        real(real32),    allocatable :: rtiles(:,:,:,:)
        complex(real32), allocatable :: g(:)
        integer                      :: n1, nk2, nrefs, ntiles, t, c, r, p, ierr
        call drop_tiles(self)
        self%refuse_kernels = .false.
        if( present(refuse) ) self%refuse_kernels = refuse
        status = 1
        call check_refs(spec, shape(ft_ref_terms), self%msg)
        if( len(self%msg) > 0 ) return
        n1     = spec%pftsz + 1
        nk2    = 2 * spec%nk
        nrefs  = size(ft_ref_terms, 3)
        ntiles = (nrefs + spec%rt - 1) / spec%rt
        ! packed on the host straight from the memos, with no complex staging: a packing on the device would leave
        ! its intermediates in MLX's cache beside the tiles
        if( spec%objfun == OBJFUN_CC )then
            call new_cc_tiles(self, spec, ft_ref_terms, status)
            return
        endif
        allocate(rtiles(2*nk2, 2*spec%rt, n1, ntiles), g(nk2), stat=ierr)
        if( ierr /= 0 )then
            self%msg = 'polarft_workspace%new: the host staging of the packed reference tiles could not be allocated'
            return
        endif
        ! a tile G of every bin: the conjugated memos of rt references, zero columns last, as the real block
        ! [[Re G, Im G], [-Im G, Re G]]
        do t = 1, ntiles
            do p = 1, n1
                do c = 1, spec%rt
                    r = (t - 1) * spec%rt + c
                    if( r <= nrefs )then
                        g = conjg(ft_ref_terms(:, p, r))
                    else
                        g = cmplx(0._real32, 0._real32, real32)
                    endif
                    rtiles(1:nk2, c, p, t)               = real(g)
                    rtiles(1:nk2, spec%rt+c, p, t)       = aimag(g)
                    rtiles(nk2+1:2*nk2, c, p, t)         = -aimag(g)
                    rtiles(nk2+1:2*nk2, spec%rt+c, p, t) = real(g)
                end do
            end do
        end do
        ! the one step of the construction that allocates on the device at once: a refusal is a status here
        call mlx_from_checked(rtiles, self%refs, ierr)
        deallocate(rtiles)
        if( ierr /= 0 )then
            self%msg = UPLOAD_REFUSED//mlx_last_error()
            call drop_tiles(self)
            return
        endif
        call finish_tiles(self, spec, nrefs, status)
    end subroutine polarft_workspace_new

    ! the correlation's two resident tiles of one parity's memos (2nk, pftsz+1, references), packed on the host as
    ! the Euclidean tile is but apart: refs_pow from the conjugated rows 1..nk (FT(REF2)), refs_cross from the
    ! conjugated rows nk+1..2nk (conj FT(REF)), each a real (2nk, 2rt, pftsz+1, ntiles)
    subroutine new_cc_tiles( self, spec, ft_ref_terms, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_tile_spec),  intent(in)    :: spec
        complex(real32),          intent(in)    :: ft_ref_terms(:,:,:)
        integer,                  intent(out)   :: status
        real(real32),    allocatable :: tpow(:,:,:,:), tcross(:,:,:,:)
        complex(real32), allocatable :: g(:)
        integer                      :: n1, nk, nrefs, ntiles, t, c, r, p, ierr
        status = 1
        n1     = spec%pftsz + 1
        nk     = spec%nk
        nrefs  = size(ft_ref_terms, 3)
        ntiles = (nrefs + spec%rt - 1) / spec%rt
        allocate(tpow(2*nk, 2*spec%rt, n1, ntiles), tcross(2*nk, 2*spec%rt, n1, ntiles), g(2*nk), stat=ierr)
        if( ierr /= 0 )then
            self%msg = 'polarft_workspace%new: the host staging of the correlation''s tiles could not be allocated'
            return
        endif
        do t = 1, ntiles
            do p = 1, n1
                do c = 1, spec%rt
                    r = (t - 1) * spec%rt + c
                    if( r <= nrefs )then
                        g = conjg(ft_ref_terms(:, p, r))
                    else
                        g = cmplx(0._real32, 0._real32, real32)
                    endif
                    tpow(1:nk, c, p, t)                 = real(g(1:nk))
                    tpow(1:nk, spec%rt+c, p, t)         = aimag(g(1:nk))
                    tpow(nk+1:2*nk, c, p, t)            = -aimag(g(1:nk))
                    tpow(nk+1:2*nk, spec%rt+c, p, t)    = real(g(1:nk))
                    tcross(1:nk, c, p, t)               = real(g(nk+1:2*nk))
                    tcross(1:nk, spec%rt+c, p, t)       = aimag(g(nk+1:2*nk))
                    tcross(nk+1:2*nk, c, p, t)          = -aimag(g(nk+1:2*nk))
                    tcross(nk+1:2*nk, spec%rt+c, p, t)  = real(g(nk+1:2*nk))
                end do
            end do
        end do
        call mlx_from_checked(tpow, self%refs_pow, ierr)
        if( ierr == 0 ) call mlx_from_checked(tcross, self%refs_cross, ierr)
        deallocate(tpow, tcross)
        if( ierr /= 0 )then
            self%msg = UPLOAD_REFUSED//mlx_last_error()
            call drop_tiles(self)
            return
        endif
        call finish_tiles(self, spec, nrefs, status)
    end subroutine new_cc_tiles

    ! the tail of spec's form beside the tiles in self%refs (the compiled one also where MLX refuses the fused
    ! kernel), the tiles evaluated and the preparation recorded; a failure drops the tiles (status /= 0, message)
    subroutine finish_tiles( self, spec, nrefs, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_tile_spec),  intent(in)    :: spec
        integer,                  intent(in)    :: nrefs
        integer,                  intent(out)   :: status
        type(mlx_function) :: f
        real(real64)       :: t0
        integer            :: ierr
        status = 1
        t0     = 0._real64
        if( self%l_prep_prof ) t0 = map_clock()
        if( spec%tail == POLARFT_TAILS%metal )then
            call polarft_workspace_new_tail(self, spec, ierr)
            if( ierr /= 0 )then
                call drop_tiles(self)
                return
            endif
        endif
        if( self%tail_form /= POLARFT_TAILS%metal )then
            ! the distances and draw as one compiled function, traced at the first tile on the current device
            f         = mlx_function(polar_tail_callback)
            self%tail = mlx_compile(f, shapeless=.false.)
        endif
        if( self%l_prep_prof ) call prep_lap(self, 5, t0)
        if( spec%objfun == OBJFUN_CC )then
            call mlx_eval([self%refs_pow, self%refs_cross], status=ierr)
        else
            call mlx_eval(self%refs, status=ierr)
        endif
        if( self%l_prep_prof ) call prep_lap(self, 6, t0)
        if( ierr /= 0 )then
            self%msg = 'polarft_workspace%new: the reference tiles could not be evaluated'
            call drop_tiles(self)
            return
        endif
        self%pftsz    = spec%pftsz
        self%nk       = spec%nk
        self%nrots    = 2 * spec%pftsz
        self%rt       = spec%rt
        self%bt       = spec%bt
        self%nrefs    = nrefs
        self%ntiles   = (nrefs + spec%rt - 1) / spec%rt
        self%objfun   = spec%objfun
        self%prepared = .true.
        status        = 0
    end subroutine finish_tiles

    module subroutine set_sections( self, bank, iref_from, nrefs, status )
        class(polarft_workspace), intent(inout) :: self
        type(mlx_array),          intent(in)    :: bank
        integer,                  intent(in)    :: iref_from, nrefs
        integer,                  intent(out)   :: status
        integer, allocatable :: bs(:)
        status   = 1
        self%msg = ''
        bs       = bank%shape()
        if( size(bs) /= 2 )then
            self%msg = 'polarft_workspace%set_sections: refused: the bank is not (pftsz nk, nspace)'
            return
        endif
        if( iref_from < 1 .or. iref_from + bs(2) - 1 > nrefs )then
            self%msg = 'polarft_workspace%set_sections: refused: the bank does not fit the references'
            return
        endif
        if( self%l_sections .and. (self%sec_npts /= bs(1) .or. self%sec_nrefs /= nrefs) )then
            self%msg = 'polarft_workspace%set_sections: refused: the bank does not match the sections held'
            return
        endif
        call self%memo_terms%kill()
        self%l_memos = .false.
        if( iref_from == 1 .and. bs(2) == nrefs )then
            ! a bank of every reference replaces the sections
            self%sections = bank
        else if( .not. self%l_sections )then
            self%sections = mlx_slice_update(mlx_zeros([bs(1), nrefs], dtype=MLX_DTYPES%complex64), bank, &
                &2, iref_from, iref_from + bs(2) - 1)
        else
            self%sections = mlx_slice_update(self%sections, bank, 2, iref_from, iref_from + bs(2) - 1)
        endif
        self%sec_npts   = bs(1)
        self%sec_nrefs  = nrefs
        self%l_sections = .true.
        status = 0
    end subroutine set_sections

    module subroutine memoize_sections( self, pftsz, nk, status )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: pftsz, nk
        integer,                  intent(out)   :: status
        type(mlx_array) :: z, ring(2), full, a2, f(2)
        real(real64)    :: t0
        status   = 1
        self%msg = ''
        if( .not. self%l_sections )then
            self%msg = 'polarft_workspace%memoize_sections: refused: no projected sections'
            return
        endif
        if( pftsz * nk /= self%sec_npts )then
            self%msg = 'polarft_workspace%memoize_sections: refused: the sections are not pftsz nk points'
            return
        endif
        t0 = 0._real64
        if( self%l_prep_prof )then
            ! under the profile only, the sections evaluated apart
            t0 = map_clock()
            call mlx_eval(self%sections, status=status)
            if( status /= 0 )then
                self%msg = 'polarft_workspace%memoize_sections: the profiled sections failed to evaluate'
                return
            endif
            call prep_lap(self, 1, t0)
        endif
        z       = reshape(self%sections, [pftsz, nk, self%sec_nrefs])
        ring(1) = z
        ring(2) = conjg(z)
        full    = mlx_concatenate(ring, dim=1)
        f(2)    = mlx_permute(mlx_slice(mlx_fft(full, dim=1), 1, 1, pftsz + 1), [2, 1, 3])
        a2      = real(z) * real(z) + aimag(z) * aimag(z)
        ring(1) = a2
        ring(2) = a2
        full    = mlx_concatenate(ring, dim=1)
        f(1)    = mlx_permute(mlx_rfft(full, dim=1), [2, 1, 3])
        ! the host memos' layout (2nk, pftsz+1, nrefs): per shell the squared modulus's bins, then the ring's
        self%memo_terms = mlx_concatenate(f, dim=1)
        if( self%l_prep_prof ) call prep_lap(self, 2, t0)
        call mlx_eval(self%memo_terms, status=status)
        if( self%l_prep_prof ) call prep_lap(self, 3, t0)
        if( status /= 0 )then
            self%msg = 'polarft_workspace%memoize_sections: the memos could not be evaluated'
            call self%memo_terms%kill()
            return
        endif
        call self%sections%kill()
        self%l_sections = .false.
        self%l_memos    = .true.
    end subroutine memoize_sections

    module subroutine new_from_memos( self, spec, status, refuse )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_tile_spec),  intent(in)    :: spec
        integer,                  intent(out)   :: status
        logical,        optional, intent(in)    :: refuse
        type(mlx_array) :: g(2), a, re, im, top(2), bottom(2), half(2)
        real(real64)    :: t0
        integer         :: n1, nk2, nrefs, ntiles, npad
        t0 = 0._real64
        if( self%l_prep_prof ) t0 = map_clock()
        call drop_tiles(self)
        self%refuse_kernels = .false.
        if( present(refuse) ) self%refuse_kernels = refuse
        status = 1
        if( .not. self%l_memos )then
            self%msg = 'polarft_workspace%new_from_memos: refused: no device memos (memoize_refs on the device route)'
            return
        endif
        if( spec%objfun == OBJFUN_CC )then
            self%msg = 'polarft_workspace%new_from_memos: refused: the correlation''s tiles are made from the host memos'
            return
        endif
        if( spec%pftsz < 2 .or. mod(spec%pftsz, 2) /= 0 .or. spec%nk < 1 .or. spec%rt < 1 .or. spec%bt < 1 )then
            self%msg = 'polarft_workspace%new_from_memos: refused: invalid tile plan'
            return
        endif
        n1     = spec%pftsz + 1
        nk2    = 2 * spec%nk
        nrefs  = self%sec_nrefs
        ntiles = (nrefs + spec%rt - 1) / spec%rt
        npad   = ntiles * spec%rt - nrefs
        ! G per bin: the conjugated memos (2nk, pftsz+1, references), a column per reference, zero columns last
        a = conjg(self%memo_terms)
        if( npad > 0 )then
            g(1) = a
            g(2) = mlx_zeros([nk2, n1, npad], dtype=MLX_DTYPES%complex64)
            a    = mlx_concatenate(g, dim=3)
        endif
        a  = mlx_permute(reshape(a, [nk2, n1, spec%rt, ntiles]), [1, 3, 2, 4])
        ! the tile G of every bin as the real block [[Re G, Im G], [-Im G, Re G]]
        re = real(a)
        im = aimag(a)
        top(1)    = re
        top(2)    = im
        bottom(1) = -im
        bottom(2) = re
        half(1)   = mlx_concatenate(top, dim=2)
        half(2)   = mlx_concatenate(bottom, dim=2)
        self%refs = mlx_concatenate(half, dim=1)
        if( self%l_prep_prof ) call prep_lap(self, 4, t0)
        call finish_tiles(self, spec, nrefs, status)
        if( status /= 0 ) return
        call self%memo_terms%kill()
        self%l_memos = .false.
    end subroutine new_from_memos

    module subroutine get_section( self, iref, pft, status )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: iref
        complex(real32),          intent(out)   :: pft(:,:)
        integer,                  intent(out)   :: status
        status   = 1
        self%msg = ''
        pft      = cmplx(0._real32, 0._real32, real32)
        if( .not. self%l_sections )then
            self%msg = 'polarft_workspace%get_section: refused: no projected sections'
            return
        endif
        if( iref < 1 .or. iref > self%sec_nrefs .or. size(pft) /= self%sec_npts )then
            self%msg = 'polarft_workspace%get_section: refused: no such section, or the wrong shape'
            return
        endif
        call mlx_to(pft, reshape(mlx_slice(self%sections, 2, iref, iref), shape(pft)), status=status)
        if( status /= 0 ) self%msg = 'polarft_workspace%get_section: the section could not be copied'
    end subroutine get_section

    module subroutine set_prep_profile( self, l_on )
        class(polarft_workspace), intent(inout) :: self
        logical,                  intent(in)    :: l_on
        self%l_prep_prof = l_on
        self%prep_s      = 0._real64
    end subroutine set_prep_profile

    pure module function prep_seconds( self ) result(t)
        class(polarft_workspace), intent(in) :: self
        real(real64) :: t(6)
        t = self%prep_s
    end function prep_seconds

    ! under the preparation's profile: the seconds since t0 added to part ip, t0 read again
    subroutine prep_lap( self, ip, t0 )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: ip
        real(real64),             intent(inout) :: t0
        real(real64) :: t
        t                = map_clock()
        self%prep_s(ip) = self%prep_s(ip) + t - t0
        t0               = t
    end subroutine prep_lap

    pure module logical function has_sections( self )
        class(polarft_workspace), intent(in) :: self
        has_sections = self%l_sections
    end function has_sections

    pure module logical function has_memos( self )
        class(polarft_workspace), intent(in) :: self
        has_memos = self%l_memos
    end function has_memos

    ! the reason memos of the shape shp cannot be prepared under spec, or an empty string
    subroutine check_refs( spec, shp, msg )
        type(polarft_tile_spec),       intent(in)  :: spec
        integer,                       intent(in)  :: shp(3)
        character(len=:), allocatable, intent(out) :: msg
        msg = ''
        if( spec%pftsz < 2 .or. mod(spec%pftsz, 2) /= 0 )then
            msg = 'polarft_workspace%new: pftsz must be even and at least 2'
        else if( spec%nk < 1 )then
            msg = 'polarft_workspace%new: nk must be at least 1'
        else if( spec%rt < 1 .or. spec%bt < 1 )then
            msg = 'polarft_workspace%new: the tile plan needs rt and bt of at least 1'
        else if( shp(3) < 1 )then
            msg = 'polarft_workspace%new: no references'
        else if( shp(1) /= 2 * spec%nk .or. shp(2) /= spec%pftsz + 1 )then
            msg = 'polarft_workspace%new: the reference memos are not (2nk, pftsz+1, references)'
        endif
    end subroutine check_refs

    module subroutine polarft_workspace_kill( self )
        class(polarft_workspace), intent(inout) :: self
        call drop_tiles(self)
        call self%kill_maps()
        call self%sections%kill()
        call self%memo_terms%kill()
        self%l_sections = .false.
        self%l_memos    = .false.
        self%sec_npts   = 0
        self%sec_nrefs  = 0
    end subroutine polarft_workspace_kill

    ! the reference tiles with the list tiles gathered from them, the blocks in flight and the record of their
    ! preparation; the shift maps stay
    subroutine drop_tiles( self )
        class(polarft_workspace), intent(inout) :: self
        integer :: i
        call polarft_workspace_drop_list(self)
        call self%refs%kill()
        call self%refs_pow%kill()
        call self%refs_cross%kill()
        call self%pair_fn%kill()
        self%l_pair = .false.
        call self%tail%kill()
        call self%tail_kernel%kill()
        call self%tail_kernel_rows%kill()
        call self%tail_par%kill()
        self%l_tail_rows = .false.
        self%tail_form   = POLARFT_TAILS%graph
        do i = 1, POLARFT_NSLOTS
            call self%slots(i)%dists%kill()
            call self%slots(i)%irots%kill()
            call self%slots(i)%rows%kill()
            call drop_classic(self%slots(i))
            self%slots(i)%busy = .false.
        end do
        if( allocated(self%rows_host) ) deallocate(self%rows_host)
        self%prepared = .false.
        self%pftsz    = 0
        self%nk       = 0
        self%nrots    = 0
        self%rt       = 0
        self%bt       = 0
        self%nrefs    = 0
        self%ntiles   = 0
        self%objfun   = OBJFUN_EUCLID
    end subroutine drop_tiles

    ! a slot's classic table and reduction released
    subroutine drop_classic( s )
        type(polarft_workspace_slot), intent(inout) :: s
        call s%tab%scores%kill()
        call s%tab%irots%kill()
        call s%pk%refs%kill()
        call s%pk%inpls%kill()
        call s%pk%corrs%kill()
        call s%pk%nevals%kill()
        s%reduce = 0
    end subroutine drop_classic

    module subroutine polarft_workspace_final( self )
        type(polarft_workspace), intent(inout) :: self
        call self%kill()
    end subroutine polarft_workspace_final

    pure module function stage_seconds( self ) result(t)
        class(polarft_workspace), intent(in) :: self
        real(real64) :: t(5)
        t = self%stage_s
    end function stage_seconds

    pure module function message( self ) result(msg)
        class(polarft_workspace), intent(in) :: self
        character(len=:), allocatable :: msg
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
    end function message

end submodule mlxf_toy_polarft_workspace_lifecycle
