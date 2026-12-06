!@descr: the polar workspace's shift maps as rows of shifted particles: band tiles, a tile's copies, rows and reductions
! A shift of the particle multiplies its ring sample at angle theta of shell k by exp(-i z sin(theta - alpha)), z =
! 2 pi k rho / box. A particle's copies at the grid's distinct shifts, taken back to bins, are scored against every
! resident reference of the band by one real product a bin and one inverse real transform: a row over the rotations
! per (reference, shift). Row (shift u, rotation r) is the map's loss at u turned back by r's angle in the
! reference's axes. The mode and the width are reduced on the device from the rows; tiles keep the rows under a
! byte budget. A block of few candidates a particle is scored against their gathered band tiles instead, a list a
! particle.
submodule (mlxf_toy_polarft_workspace) mlxf_toy_polarft_workspace_shiftrows
use, intrinsic :: iso_fortran_env, only: int32, int64
use mlxf,           only: mlx_from, mlx_to, mlx_eval, mlx_take, mlx_take_along_dim, mlx_permute, mlx_concatenate, &
                          mlx_slice, mlx_fft, mlx_ifft, mlx_irfft, reshape, matmul, conjg, real, aimag, cmplx, sum, &
                          maxval, maxloc, merge, exp, sqrt, max
use mlxf_test_defs, only: POLAR_MAP_LOG_CUT, POLAR_ROWS_GATHER_PARTS, POLAR_ROWS_GATHER_BYTES_PART
implicit none

! what every tile of a block shares: the particles' band bins and CTF memos (pftsz+1, nkb, particles) on the device,
! the rows' log prior with the cell's log area (1, nud, 1) and flat, their shift components (1, nud, 1) and flat,
! the cells a row stands for (1, nud, 1), the directions' indices (1, nalpha, 1), and on the host each particle's
! tempered and physical inverse temperature over its weighted square sum per reference (padded references, particles),
! and nsel, the candidates of a particle whose widths a tile makes: the largest count of a particle's distinct
! candidates in one band tile, rounded up to a granule of the tile so that the blocks of a fill share a few shapes
! (MLX keeps the buffers of every shape it has met)
type :: rows_shared
    integer                   :: nsel = 0
    type(mlx_array)           :: xdev
    type(mlx_array)           :: c2dev
    type(mlx_array)           :: cp
    type(mlx_array)           :: cpflat
    type(mlx_array)           :: ux
    type(mlx_array)           :: uy
    type(mlx_array)           :: uxflat
    type(mlx_array)           :: uyflat
    type(mlx_array)           :: mult
    type(mlx_array)           :: alphaidx
    real(real32), allocatable :: s(:,:)
    real(real32), allocatable :: sph(:,:)
end type rows_shared

! one tile: its particles b0..b1 of the block and its band tile of references; the particles' packed copies
! (nud pt, 2 nkb, pftsz+1) and packed CTF memos (pt, 2 nkb, pftsz+1) on the device; each particle's candidates
! among the tile's references, sel (the block's count, pt; padded with the particle's first, or 1) and their
! counts nsel (pt): the pairs whose widths are made (whole: every reference of the tile, when the candidates are
! more than two thirds of them and gathering their rows would cost more than it saves); per (reference, particle) the mode's radius, rotation and
! direction, its loss and the width (-1 outside the candidates), and the rows' losses (nrots, rtm, nud, pt) when
! the maps are asked for. nref is the tile's references and s, sph (nref, pt) its pairs' inverse temperatures over
! the particle's weighted square sum. A gathered tile holds, in place of a band tile, each particle's own list of
! references glist (nref, pt), the block's candidates filled with the particle's first; its copies are laid out
! (shift, shells, bin, particle)
type :: rows_tile
    integer                   :: b0 = 0
    integer                   :: b1 = 0
    integer                   :: t  = 0
    type(mlx_array)           :: a
    type(mlx_array)           :: a2
    logical                   :: whole    = .false.
    logical                   :: gathered = .false.
    integer                   :: nref     = 0
    integer,      allocatable :: sel(:,:)
    integer,      allocatable :: nsel(:)
    integer,      allocatable :: glist(:,:)
    real(real32), allocatable :: s(:,:)
    real(real32), allocatable :: sph(:,:)
    integer,      allocatable :: irho(:,:)
    integer,      allocatable :: irot(:,:)
    integer,      allocatable :: ialpha(:,:)
    real(real32), allocatable :: loss(:,:)
    real(real32), allocatable :: sdev(:,:)
    real(real32), allocatable :: lrows(:,:,:,:)
end type rows_tile

contains

    module subroutine prepare_rows( self, spec, ft_ref_terms, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_spec),   intent(in)    :: spec
        complex(real32),          intent(in)    :: ft_ref_terms(:,:,:)
        integer,                  intent(out)   :: status
        real(real32),    allocatable :: ringt(:,:,:,:), powt(:,:,:,:)
        complex(real32), allocatable :: phase(:,:,:), g(:)
        integer(int32),  allocatable :: cellrow(:)
        real(real64)                 :: theta, alpha, z
        integer(int64)               :: cap
        integer                      :: im, nk, n1, nrots, nrefs, nkb, nrho, nalpha, nud, rtm, ntm, i0, iu, ir, j, q, k
        integer                      :: t, c, r, p, ierr
        status = 1
        im     = spec%imap
        nk     = size(ft_ref_terms, 1) / 2
        n1     = size(ft_ref_terms, 2)
        nrots  = self%maps(im)%nrots
        nrefs  = self%maps(im)%nrefs
        nkb    = self%maps(im)%nkb
        nrho   = self%maps(im)%nrho
        nalpha = self%maps(im)%nalpha
        ! the distinct shifts: a first radius of zero is one shift, which its nalpha cells share
        i0 = 0
        if( .not. (spec%rho(1) > 0._real64) ) i0 = 1
        nud = (nrho - i0) * nalpha + i0
        ! the byte budget: the pairs (reference, particle) whose rows a tile may hold, the references first
        cap = spec%tile_bytes / (4_int64 * int(nrots, int64) * int(nud, int64))
        if( cap < 1_int64 )then
            self%msg = 'polarft_workspace%prepare_maps: refused: the byte budget of a tile holds no pair''s rows'
            return
        endif
        rtm = int(min(int(nrefs, int64), cap))
        ntm = (nrefs + rtm - 1) / rtm
        rtm = (nrefs + ntm - 1) / ntm
        allocate(ringt(2 * nkb, 2 * rtm, n1, ntm), powt(2 * nkb, 2 * rtm, n1, ntm), g(nkb), phase(nrots, nkb, nud), &
            &cellrow(nalpha * nrho), self%maps(im)%rowrho(nud), self%maps(im)%rowalpha(nud), &
            &self%maps(im)%rowmult(nud), stat=ierr)
        if( ierr /= 0 )then
            self%msg = 'polarft_workspace%prepare_maps: the host staging of the band tiles could not be allocated'
            return
        endif
        ! a band tile G of every bin: the weighted conjugated memos of rtm references, zero columns last, as the real
        ! block [[Re G, Im G], [-Im G, Re G]], so that a copy's (Re, Im) row times it is the complex sum over the shells
        do t = 1, ntm
            do p = 1, n1
                do c = 1, rtm
                    r = (t - 1) * rtm + c
                    g = cmplx(0._real32, 0._real32, real32)
                    if( r <= nrefs ) g = real(spec%weights, real32) * conjg(ft_ref_terms(nk + 1:nk + nkb, p, r))
                    ringt(1:nkb, c, p, t)                 = real(g)
                    ringt(1:nkb, rtm + c, p, t)           = aimag(g)
                    ringt(nkb + 1:2 * nkb, c, p, t)       = -aimag(g)
                    ringt(nkb + 1:2 * nkb, rtm + c, p, t) = real(g)
                    g = cmplx(0._real32, 0._real32, real32)
                    if( r <= nrefs ) g = real(spec%weights, real32) * conjg(ft_ref_terms(1:nkb, p, r))
                    powt(1:nkb, c, p, t)                 = real(g)
                    powt(1:nkb, rtm + c, p, t)           = aimag(g)
                    powt(nkb + 1:2 * nkb, c, p, t)       = -aimag(g)
                    powt(nkb + 1:2 * nkb, rtm + c, p, t) = real(g)
                end do
            end do
        end do
        ! each cell's row, each row's cell, and the phase of the row's shift at every ring position and shell
        do ir = 1, nrho
            do j = 1, nalpha
                iu = (ir - 1 - i0) * nalpha + j + i0
                if( ir <= i0 ) iu = 1
                cellrow(j + (ir - 1) * nalpha) = int(iu, int32)
                if( ir <= i0 .and. j > 1 ) cycle
                self%maps(im)%rowrho(iu)   = ir
                self%maps(im)%rowalpha(iu) = j
                self%maps(im)%rowmult(iu)  = merge(nalpha, 1, ir <= i0)
                alpha = 2._real64 * acos(-1._real64) * real(j - 1, real64) / real(nalpha, real64)
                do k = 1, nkb
                    z = 2._real64 * acos(-1._real64) * real(spec%kfrom + k - 1, real64) * spec%rho(ir) / &
                        &real(spec%box, real64)
                    do q = 1, nrots
                        theta = 2._real64 * acos(-1._real64) * real(q - 1, real64) / real(nrots, real64)
                        phase(q, k, iu) = cmplx(cos(z * sin(theta - alpha)), -sin(z * sin(theta - alpha)), real32)
                    end do
                end do
            end do
        end do
        self%maps(im)%ringt   = mlx_from(ringt)
        self%maps(im)%powt    = mlx_from(powt)
        self%maps(im)%phase   = mlx_from(phase)
        self%maps(im)%cellrow = mlx_from(cellrow)
        call mlx_eval([self%maps(im)%ringt, self%maps(im)%powt, self%maps(im)%phase, self%maps(im)%cellrow], status=ierr)
        if( ierr /= 0 )then
            self%msg = 'polarft_workspace%prepare_maps: the band tiles could not be evaluated'
            return
        endif
        self%maps(im)%nud        = nud
        self%maps(im)%rtm        = rtm
        self%maps(im)%ntm        = ntm
        self%maps(im)%tile_bytes = spec%tile_bytes
        status = 0
    end subroutine prepare_rows

    module subroutine drop_rows( self, imap )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: imap
        call self%maps(imap)%ringt%kill()
        call self%maps(imap)%powt%kill()
        call self%maps(imap)%phase%kill()
        call self%maps(imap)%cellrow%kill()
        if( allocated(self%maps(imap)%rowrho) ) deallocate(self%maps(imap)%rowrho)
        if( allocated(self%maps(imap)%rowalpha) ) deallocate(self%maps(imap)%rowalpha)
        if( allocated(self%maps(imap)%rowmult) ) deallocate(self%maps(imap)%rowmult)
        self%maps(imap)%nud        = 0
        self%maps(imap)%rtm        = 0
        self%maps(imap)%ntm        = 0
        self%maps(imap)%tile_bytes = 0_int64
    end subroutine drop_rows

    pure module function map_rows_seconds( self ) result(t)
        class(polarft_workspace), intent(in) :: self
        real(real64) :: t(2)
        t = self%rstage_s
    end function map_rows_seconds

    module subroutine score_rows( self, mblk, ft_ctf2, ft_ptcl_ctf, res )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_block),  intent(in)    :: mblk
        complex(real32),          intent(in)    :: ft_ctf2(:,:,:), ft_ptcl_ctf(:,:,:)
        type(polar_map_results),  intent(out)   :: res
        type(rows_shared) :: sh
        type(rows_tile)   :: tl
        integer           :: im, nb, ncand, nrots, nrho, nalpha, nud, rtm, ntm, pt, b0, b, c, r, cl, bl, t, status
        im     = mblk%imap
        nb     = size(mblk%islots)
        ncand  = size(mblk%cands, 1)
        nrots  = self%maps(im)%nrots
        nrho   = self%maps(im)%nrho
        nalpha = self%maps(im)%nalpha
        nud    = self%maps(im)%nud
        rtm    = self%maps(im)%rtm
        ntm    = self%maps(im)%ntm
        if( mblk%evidence )then
            self%msg = 'polarft_workspace%score_maps: refused: the rows of shifted particles give the mode and the '// &
                &'width, no evidence'
            return
        endif
        call share_rows(self, mblk, ft_ctf2, ft_ptcl_ctf, sh)
        if( len(self%msg) > 0 ) return
        allocate(res%loss(ncand, nb), res%sdev(ncand, nb), res%irot(ncand, nb), res%irho(ncand, nb), &
            &res%ialpha(ncand, nb), res%shifts(2, ncand, nb))
        if( mblk%maps ) allocate(res%maps(nalpha, nrots, nrho, ncand, nb))
        if( gather_size(ncand, self%maps(im)%nrefs) > 0 )then
            call score_gathered(self, mblk, sh, res)
            return
        endif
        ! the particles of a tile: what the byte budget leaves beside the band tile's references
        pt = int(min(int(nb, int64), max(1_int64, self%maps(im)%tile_bytes / (4_int64 * int(nrots, int64) * &
            &int(nud, int64) * int(rtm, int64)))))
        tl%nref = rtm
        do b0 = 1, nb, pt
            tl%b0 = b0
            tl%b1 = min(nb, b0 + pt - 1)
            call tile_copies(self, mblk, sh, tl, status)
            do t = 1, ntm
                tl%t   = t
                tl%s   = sh%s((t - 1) * rtm + 1:t * rtm, tl%b0:tl%b1)
                tl%sph = sh%sph((t - 1) * rtm + 1:t * rtm, tl%b0:tl%b1)
                call tile_candidates(mblk, rtm, sh%nsel, tl)
                if( status == 0 ) call tile_rows(self, mblk, sh, tl, status)
                if( status /= 0 )then
                    if( len(self%msg) == 0 ) self%msg = 'polarft_workspace%score_maps: a tile of rows could not be '// &
                        &'evaluated'
                    return
                endif
                ! the block's candidates among the tile's pairs
                do b = tl%b0, tl%b1
                    bl = b - tl%b0 + 1
                    do c = 1, ncand
                        r = mblk%cands(c, b)
                        if( (r - 1) / rtm + 1 /= tl%t ) cycle
                        cl = r - (tl%t - 1) * rtm
                        call read_pair(self, mblk, tl, [c, b, cl, bl], res)
                    end do
                end do
            end do
            call tl%a%kill()
            call tl%a2%kill()
        end do
    end subroutine score_rows

    ! the candidate pair (c, b) of the block read from the pair (cl, bl) of a tile's reductions, ij = [c, b, cl, bl]:
    ! the mode, its loss and width (-1 above the pair's cutoff), the mode's shift in the reference's axes, the row's
    ! turned back by the rotation's angle, and the pair's rows as the map's cells when the maps are asked for
    subroutine read_pair( self, mblk, tl, ij, res )
        class(polarft_workspace), intent(in)    :: self
        type(polarft_map_block),  intent(in)    :: mblk
        type(rows_tile),          intent(in)    :: tl
        integer,                  intent(in)    :: ij(4)
        type(polar_map_results),  intent(inout) :: res
        real(real64) :: th
        integer      :: im, c, b, cl, bl, nalpha, nrho, iu, ia, ir
        im     = mblk%imap
        c      = ij(1)
        b      = ij(2)
        cl     = ij(3)
        bl     = ij(4)
        nalpha = self%maps(im)%nalpha
        nrho   = self%maps(im)%nrho
        res%loss(c, b)   = tl%loss(cl, bl)
        res%sdev(c, b)   = tl%sdev(cl, bl)
        res%irot(c, b)   = tl%irot(cl, bl)
        res%irho(c, b)   = tl%irho(cl, bl)
        res%ialpha(c, b) = tl%ialpha(cl, bl)
        th = 2._real64 * acos(-1._real64) * (real(res%ialpha(c, b) - 1, real64) / real(nalpha, real64) - &
            &real(res%irot(c, b) - 1, real64) / real(self%maps(im)%nrots, real64))
        res%shifts(:, c, b) = self%maps(im)%rho(res%irho(c, b)) * [cos(th), sin(th)]
        if( allocated(mblk%width_cutoff) )then
            if( res%loss(c, b) > mblk%width_cutoff(c, b) ) res%sdev(c, b) = -1._real32
        endif
        if( .not. mblk%maps ) return
        do ir = 1, nrho
            do ia = 1, nalpha
                iu = (ir - 1) * nalpha + ia - (nalpha * nrho - self%maps(im)%nud)
                if( iu < 1 ) iu = 1
                res%maps(ia, :, ir, c, b) = tl%lrows(:, cl, iu, bl)
            end do
        end do
    end subroutine read_pair

    ! the references a gathered tile lists for a block of ncand candidates a particle among nrefs references: the
    ! references over POLAR_ROWS_GATHER_PARTS' first or second part, whichever holds the candidates; 0 when neither
    ! does (every resident reference is scored)
    pure integer function gather_size( ncand, nrefs ) result(n)
        integer, intent(in) :: ncand, nrefs
        integer :: k
        n = 0
        do k = 1, size(POLAR_ROWS_GATHER_PARTS)
            if( ncand <= (nrefs + POLAR_ROWS_GATHER_PARTS(k) - 1) / POLAR_ROWS_GATHER_PARTS(k) )then
                n = (nrefs + POLAR_ROWS_GATHER_PARTS(k) - 1) / POLAR_ROWS_GATHER_PARTS(k)
                return
            endif
        end do
    end function gather_size

    ! a checked block of few candidates a particle: each particle's candidates gathered from the band tiles, the
    ! list filled with its first; tiles of as many particles as a share of the byte budget holds; every listed
    ! pair's mode and width, read at the candidates' places
    subroutine score_gathered( self, mblk, sh, res )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_block),  intent(in)    :: mblk
        type(rows_shared),        intent(in)    :: sh
        type(polar_map_results),  intent(inout) :: res
        type(rows_tile) :: tl
        integer         :: im, nb, ncand, ng, pt, ptl, b0, b, bl, c, status
        im    = mblk%imap
        nb    = size(mblk%islots)
        ncand = size(mblk%cands, 1)
        ng    = gather_size(ncand, self%maps(im)%nrefs)
        pt    = int(min(int(nb, int64), max(1_int64, self%maps(im)%tile_bytes / (int(POLAR_ROWS_GATHER_BYTES_PART, &
            &int64) * 4_int64 * int(self%maps(im)%nrots, int64) * int(self%maps(im)%nud, int64) * int(ng, int64)))))
        tl%gathered = .true.
        tl%whole    = .true.
        tl%nref     = ng
        tl%t        = 1
        do b0 = 1, nb, pt
            tl%b0 = b0
            tl%b1 = min(nb, b0 + pt - 1)
            ptl   = tl%b1 - tl%b0 + 1
            if( allocated(tl%glist) ) deallocate(tl%glist, tl%s, tl%sph, tl%sel, tl%nsel)
            allocate(tl%glist(ng, ptl), tl%s(ng, ptl), tl%sph(ng, ptl), tl%sel(ng, ptl), tl%nsel(ptl))
            tl%sph  = 0._real32
            tl%nsel = ng
            do b = tl%b0, tl%b1
                bl = b - tl%b0 + 1
                tl%glist(1:ncand, bl) = mblk%cands(:, b)
                tl%glist(ncand + 1:, bl) = mblk%cands(1, b)
                tl%s(1:ncand, bl)     = mblk%temps(:, b) / real(mblk%ptclpow(b), real32)
                tl%s(ncand + 1:, bl)  = tl%s(1, bl)
                if( mblk%widths )then
                    tl%sph(1:ncand, bl)    = mblk%temps_phys(:, b) / real(mblk%ptclpow(b), real32)
                    tl%sph(ncand + 1:, bl) = tl%sph(1, bl)
                endif
                tl%sel(:, bl) = [(c, c = 1, ng)]
            end do
            call tile_copies(self, mblk, sh, tl, status)
            if( status == 0 ) call tile_rows(self, mblk, sh, tl, status)
            if( status /= 0 )then
                if( len(self%msg) == 0 ) self%msg = 'polarft_workspace%score_maps: a gathered tile of rows could not '// &
                    &'be evaluated'
                return
            endif
            do b = tl%b0, tl%b1
                do c = 1, ncand
                    call read_pair(self, mblk, tl, [c, b, c, b - tl%b0 + 1], res)
                end do
            end do
            call tl%a%kill()
            call tl%a2%kill()
        end do
    end subroutine score_gathered

    ! each particle's candidates among the references of tile tl%t, once each, into tl%sel and tl%nsel
    subroutine tile_candidates( mblk, rtm, nsel, tl )
        type(polarft_map_block), intent(in)    :: mblk
        integer,                 intent(in)    :: rtm, nsel
        type(rows_tile),         intent(inout) :: tl
        logical, allocatable :: seen(:)
        integer, allocatable :: sel(:,:)
        integer              :: pt, ncand, b, bl, c, r, cl
        pt    = tl%b1 - tl%b0 + 1
        ncand = size(mblk%cands, 1)
        if( allocated(tl%nsel) ) deallocate(tl%nsel, tl%sel)
        allocate(tl%nsel(pt))
        tl%whole = 3 * nsel > 2 * rtm
        if( tl%whole )then
            allocate(tl%sel(rtm, pt))
            do bl = 1, pt
                tl%sel(:, bl) = [(cl, cl = 1, rtm)]
            end do
            tl%nsel = rtm
            return
        endif
        allocate(seen(rtm), sel(nsel, pt))
        tl%nsel = 0
        sel     = 1
        do b = tl%b0, tl%b1
            bl   = b - tl%b0 + 1
            seen = .false.
            do c = 1, ncand
                r = mblk%cands(c, b)
                if( (r - 1) / rtm + 1 /= tl%t ) cycle
                cl = r - (tl%t - 1) * rtm
                if( seen(cl) ) cycle
                seen(cl)             = .true.
                tl%nsel(bl)          = tl%nsel(bl) + 1
                sel(tl%nsel(bl), bl) = cl
            end do
            if( tl%nsel(bl) > 0 ) sel(tl%nsel(bl) + 1:, bl) = sel(1, bl)
        end do
        call move_alloc(sel, tl%sel)
    end subroutine tile_candidates

    ! what the tiles of a block share (rows_shared), or a refusal in msg: a reference listed twice for a particle
    ! takes one temperature, since every reference of a tile is scored once
    subroutine share_rows( self, mblk, ft_ctf2, ft_ptcl_ctf, sh )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_block),  intent(in)    :: mblk
        complex(real32),          intent(in)    :: ft_ctf2(:,:,:), ft_ptcl_ctf(:,:,:)
        type(rows_shared),        intent(out)   :: sh
        complex(real32), allocatable :: xb(:,:,:), c2(:,:,:)
        real(real32),    allocatable :: cp(:), ux(:), uy(:), mult(:)
        logical,         allocatable :: seen(:)
        real(real64)                 :: alpha, rho
        real(real32)                 :: s, sph
        integer,         allocatable :: ntile(:)
        integer                      :: im, nb, ncand, n1, nkb, nud, nalpha, npad, rtm, granule, b, c, r, iu, j
        im     = mblk%imap
        nb     = size(mblk%islots)
        ncand  = size(mblk%cands, 1)
        n1     = self%maps(im)%pftsz + 1
        nkb    = self%maps(im)%nkb
        nud    = self%maps(im)%nud
        nalpha = self%maps(im)%nalpha
        rtm    = self%maps(im)%rtm
        npad   = rtm * self%maps(im)%ntm
        allocate(sh%s(npad, nb), sh%sph(npad, nb), seen(npad), ntile(self%maps(im)%ntm), xb(n1, nkb, nb), &
            &c2(n1, nkb, nb))
        sh%sph  = 0._real32
        sh%nsel = 0
        do b = 1, nb
            xb(:, :, b) = ft_ptcl_ctf(:, 1:nkb, mblk%islots(b))
            c2(:, :, b) = ft_ctf2(:, 1:nkb, mblk%islots(b))
            ! a reference outside the candidates is scored at the first candidate's temperatures and never read
            sh%s(:, b) = mblk%temps(1, b) / real(mblk%ptclpow(b), real32)
            if( mblk%widths ) sh%sph(:, b) = mblk%temps_phys(1, b) / real(mblk%ptclpow(b), real32)
            seen  = .false.
            ntile = 0
            do c = 1, ncand
                r   = mblk%cands(c, b)
                if( .not. seen(r) ) ntile((r - 1) / rtm + 1) = ntile((r - 1) / rtm + 1) + 1
                s   = mblk%temps(c, b) / real(mblk%ptclpow(b), real32)
                sph = 0._real32
                if( mblk%widths ) sph = mblk%temps_phys(c, b) / real(mblk%ptclpow(b), real32)
                if( seen(r) )then
                    if( abs(s - sh%s(r, b)) > 0._real32 .or. abs(sph - sh%sph(r, b)) > 0._real32 )then
                        self%msg = 'polarft_workspace%score_maps: refused: under the rows form a reference listed '// &
                            &'twice for a particle takes one temperature'
                        return
                    endif
                endif
                seen(r)      = .true.
                sh%s(r, b)   = s
                sh%sph(r, b) = sph
            end do
            sh%nsel = max(sh%nsel, maxval(ntile))
        end do
        granule = max(1, rtm / 32)
        sh%nsel = min(rtm, ((sh%nsel + granule - 1) / granule) * granule)
        allocate(cp(nud), ux(nud), uy(nud), mult(nud))
        do iu = 1, nud
            rho      = self%maps(im)%rho(self%maps(im)%rowrho(iu))
            alpha    = 2._real64 * acos(-1._real64) * real(self%maps(im)%rowalpha(iu) - 1, real64) / real(nalpha, real64)
            cp(iu)   = real(-mblk%prior_w * rho**2 + log(self%maps(im)%area(self%maps(im)%rowrho(iu))), real32)
            ux(iu)   = real(rho * cos(alpha), real32)
            uy(iu)   = real(rho * sin(alpha), real32)
            mult(iu) = real(self%maps(im)%rowmult(iu), real32)
        end do
        sh%xdev     = mlx_from(xb)
        sh%c2dev    = mlx_from(c2)
        sh%cpflat   = mlx_from(cp)
        sh%uxflat   = mlx_from(ux)
        sh%uyflat   = mlx_from(uy)
        sh%cp       = mlx_from(reshape(cp, [1, nud, 1]))
        sh%ux       = mlx_from(reshape(ux, [1, nud, 1]))
        sh%uy       = mlx_from(reshape(uy, [1, nud, 1]))
        sh%mult     = mlx_from(reshape(mult, [1, nud, 1]))
        sh%alphaidx = mlx_from(reshape([(int(j, int32), j = 1, nalpha)], [1, nalpha, 1]))
    end subroutine share_rows

    ! a tile's particles as packed copies: the ring of each particle's band bins times the phase of every distinct
    ! shift, back to the first pftsz+1 bins, laid out (shift and particle, real then imaginary parts along the shells,
    ! bin); and the particles' CTF memos alike (particle, shells, bin)
    subroutine tile_copies( self, mblk, sh, tl, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_block),  intent(in)    :: mblk
        type(rows_shared),        intent(in)    :: sh
        type(rows_tile),          intent(inout) :: tl
        integer,                  intent(out)   :: status
        type(mlx_array) :: itile, xb, ring, cop, sp, c2, parts(2)
        real(real64)    :: t0
        integer         :: im, pt, n1, nrots, nkb, nud, b
        status = 0
        im     = mblk%imap
        pt     = tl%b1 - tl%b0 + 1
        n1     = self%maps(im)%pftsz + 1
        nrots  = self%maps(im)%nrots
        nkb    = self%maps(im)%nkb
        nud    = self%maps(im)%nud
        t0     = map_clock()
        itile  = mlx_from([(int(b, int32), b = tl%b0, tl%b1)])
        xb     = mlx_take(sh%xdev, itile, 3)
        ring   = mlx_ifft(full_bins(xb, n1), 1)
        cop    = reshape(ring, [nrots, nkb, 1, pt]) * self%maps(im)%phase
        sp     = mlx_slice(mlx_fft(cop, 1), [1, 1, 1, 1], [n1, nkb, nud, pt])
        if( tl%gathered )then
            ! (shift, shells, bin, particle): a product a bin and particle against the particle's own list
            sp = mlx_permute(sp, [3, 2, 1, 4])
            c2 = reshape(mlx_permute(mlx_take(sh%c2dev, itile, 3), [2, 1, 3]), [1, nkb, n1, pt])
        else
            sp = reshape(mlx_permute(sp, [3, 4, 2, 1]), [nud * pt, nkb, n1])
            c2 = mlx_permute(mlx_take(sh%c2dev, itile, 3), [3, 2, 1])
        endif
        parts(1) = real(sp)
        parts(2) = aimag(sp)
        tl%a     = mlx_concatenate(parts, 2)
        parts(1) = real(c2)
        parts(2) = aimag(c2)
        tl%a2    = mlx_concatenate(parts, 2)
        if( .not. mblk%profile ) return
        call mlx_eval([tl%a, tl%a2], status=status)
        self%rstage_s(1) = self%rstage_s(1) + (map_clock() - t0)
        self%mstage_s(1) = self%mstage_s(1) + (map_clock() - t0)
    end subroutine tile_copies

    ! the full ring's bins (nrots, ...) of memo bins b (pftsz+1, ...): F[nrots - m] = (-1)^m conj(F[m])
    function full_bins( b, n1 ) result(f)
        type(mlx_array), intent(in) :: b
        integer,         intent(in) :: n1
        type(mlx_array) :: f
        type(mlx_array) :: parts(2), irev, sgn
        integer(int32)  :: rev(n1 - 2)
        real(real32)    :: s(n1 - 2)
        integer         :: m
        do m = 1, n1 - 2
            rev(m) = int(n1 - m, int32)
            s(m)   = real(1 - 2 * mod(n1 - 1 - m, 2), real32)
        end do
        irev     = mlx_from(rev)
        sgn      = mlx_from(s)
        parts(1) = b
        parts(2) = conjg(mlx_take(b, irev, 1)) * sgn
        f        = mlx_concatenate(parts, 1)
    end function full_bins

    ! one tile on the device: the rows of the tile's copies against its band tile (or the particles' gathered lists),
    ! d = cross - refpow (nrots, references of the tile, nud, pt), the loss being 1 - d / ptclpow; each pair's mode by the largest log mass, the lowest radius, then the
    ! lowest rotation, then the lowest direction among equals; its width at the physical temperature about the
    ! physical mode, a row's weight summed over its rotations and counted once for each cell it stands for
    subroutine tile_rows( self, mblk, sh, tl, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_block),  intent(in)    :: mblk
        type(rows_shared),        intent(in)    :: sh
        type(rows_tile),          intent(inout) :: tl
        integer,                  intent(out)   :: status
        type(mlx_array)           :: d, pp, s, dmax, m, vt, ringmax, irm, jr, slab, lws, s4, m4, irot, irot4, arow
        type(mlx_array)           :: ialpha, dmode, loss, sdev, lrows
        real(real32), allocatable :: pw(:), wsel(:,:)
        real(real64)              :: t0
        integer                   :: im, pt, nrots, nud, rtm, nalpha, nrho, b, k
        logical                   :: l_widths
        status = 0
        im     = mblk%imap
        pt     = tl%b1 - tl%b0 + 1
        nrots  = self%maps(im)%nrots
        nud    = self%maps(im)%nud
        rtm    = tl%nref
        nalpha = self%maps(im)%nalpha
        nrho   = self%maps(im)%nrho
        allocate(pw(pt))
        do b = tl%b0, tl%b1
            pw(b - tl%b0 + 1) = real(mblk%ptclpow(b), real32)
        end do
        t0  = map_clock()
        d   = tile_differences(self, im, tl)
        if( mblk%profile )then
            call mlx_eval([d], status=status)
            if( status /= 0 ) return
            self%rstage_s(2) = self%rstage_s(2) + (map_clock() - t0)
            self%mstage_s(1) = self%mstage_s(1) + (map_clock() - t0)
        endif
        t0  = map_clock()
        pp  = mlx_from(reshape(pw, [1, 1, pt]))
        s   = mlx_from(reshape(tl%s, [rtm, 1, pt]))
        ! each shift's best over the rotations, the pair's best, and the shifts' log mass at their best rotation
        dmax = maxval(d, 1)
        m    = maxval(dmax, 2, keepdims=.true.)
        vt   = sh%cp + s * (dmax - m)
        ! the first radius holding the largest log mass, then on its cells the first rotation and the first direction
        ringmax = maxval(reshape(mlx_take(vt, self%maps(im)%cellrow, 2), [rtm, nalpha, nrho, pt]), 2)
        irm     = maxloc(ringmax, 2)
        jr      = mlx_take(self%maps(im)%cellrow, reshape((irm - 1) * nalpha, [rtm, 1, pt]) + sh%alphaidx)
        slab    = mlx_take_along_dim(d, reshape(jr, [1, rtm, nalpha, pt]), 3)
        s4      = reshape(s, [1, rtm, 1, pt])
        m4      = reshape(m, [1, rtm, 1, pt])
        lws     = reshape(mlx_take(sh%cpflat, jr), [1, rtm, nalpha, pt]) + s4 * (slab - m4)
        irot    = maxloc(maxval(lws, 3), 1)
        irot4   = reshape(irot, [1, rtm, 1, pt])
        arow    = reshape(mlx_take_along_dim(lws, irot4, 1), [rtm, nalpha, pt])
        ialpha  = maxloc(arow, 2)
        dmode   = mlx_take_along_dim(reshape(mlx_take_along_dim(slab, irot4, 1), [rtm, nalpha, pt]), &
            &reshape(ialpha, [rtm, 1, pt]), 2)
        loss    = reshape(1._real32 - dmode / pp, [rtm, pt])
        if( mblk%profile )then
            call mlx_eval([irm, irot, ialpha, loss], status=status)
            if( status /= 0 ) return
            self%mstage_s(2) = self%mstage_s(2) + (map_clock() - t0)
        endif
        t0 = map_clock()
        l_widths = mblk%widths .and. size(tl%sel, 1) > 0
        if( l_widths )then
            sdev = tile_widths(sh, tl, d, dmax, m)
            if( mblk%profile )then
                call mlx_eval([sdev], status=status)
                if( status /= 0 ) return
            endif
        endif
        if( mblk%profile ) self%mstage_s(3) = self%mstage_s(3) + (map_clock() - t0)
        t0 = map_clock()
        if( mblk%maps ) lrows = 1._real32 - d / reshape(pp, [1, 1, 1, pt])
        ! the rows and what was made of them are released as the graph is evaluated: only the outputs stay
        call d%kill()
        call slab%kill()
        call lws%kill()
        call dmax%kill()
        if( allocated(tl%loss) ) deallocate(tl%irho, tl%irot, tl%ialpha, tl%loss, tl%sdev)
        allocate(tl%irho(rtm, pt), tl%irot(rtm, pt), tl%ialpha(rtm, pt), tl%loss(rtm, pt), tl%sdev(rtm, pt))
        tl%sdev = -1._real32
        if( l_widths )then
            call mlx_eval([irm, irot, ialpha, loss, sdev], status=status)
        else
            call mlx_eval([irm, irot, ialpha, loss], status=status)
        endif
        if( status == 0 ) call mlx_to(tl%irho, irm, status=status)
        if( status == 0 ) call mlx_to(tl%irot, irot, status=status)
        if( status == 0 ) call mlx_to(tl%ialpha, ialpha, status=status)
        if( status == 0 ) call mlx_to(tl%loss, loss, status=status)
        if( status == 0 .and. l_widths )then
            allocate(wsel(size(tl%sel, 1), pt))
            call mlx_to(wsel, sdev, status=status)
            do b = 1, pt
                do k = 1, tl%nsel(b)
                    tl%sdev(tl%sel(k, b), b) = wsel(k, b)
                end do
            end do
        endif
        if( status == 0 .and. mblk%maps )then
            if( allocated(tl%lrows) ) deallocate(tl%lrows)
            allocate(tl%lrows(nrots, rtm, nud, pt))
            call mlx_to(tl%lrows, lrows, status=status)
        endif
        if( mblk%profile ) self%mstage_s(4) = self%mstage_s(4) + (map_clock() - t0)
    end subroutine tile_rows

    ! the rows of a tile less the reference's power: each copy's packed row times the band tile is the complex sum
    ! over the shells of every bin, whose inverse real transform is the cross term at every rotation; the CTF memos
    ! against the squared modulus's tile give the reference's weighted power under the rotated CTF; (nrots, rtm,
    ! nud, pt)
    function tile_differences( self, im, tl ) result(d)
        class(polarft_workspace), intent(in) :: self
        integer,                  intent(in) :: im
        type(rows_tile),          intent(in) :: tl
        type(mlx_array) :: d
        type(mlx_array) :: g, prod, cross, rp, gl(2)
        integer         :: pt, n1, nrots, nkb, nud, rtm
        pt    = tl%b1 - tl%b0 + 1
        n1    = self%maps(im)%pftsz + 1
        nrots = self%maps(im)%nrots
        nkb   = self%maps(im)%nkb
        nud   = self%maps(im)%nud
        rtm   = self%maps(im)%rtm
        if( tl%gathered )then
            ! a product a bin and particle: the particle's copies against its own listed references
            call band_list_tiles(self, im, tl%glist, gl)
            cross = gathered_rows(matmul(tl%a, gl(1)), tl%nref, nrots)
            rp    = gathered_rows(matmul(tl%a2, gl(2)), tl%nref, nrots) * 0.5_real32
            d     = cross - rp
            return
        endif
        g     = reshape(mlx_slice(self%maps(im)%ringt, 4, tl%t, tl%t), [2 * nkb, 2 * rtm, n1])
        prod  = matmul(tl%a, g)
        cross = reshape(packed_rows(prod, rtm, nrots), [nrots, rtm, nud, pt])
        g     = reshape(mlx_slice(self%maps(im)%powt, 4, tl%t, tl%t), [2 * nkb, 2 * rtm, n1])
        prod  = matmul(tl%a2, g)
        rp    = reshape(packed_rows(prod, rtm, nrots) * 0.5_real32, [nrots, rtm, 1, pt])
        d     = cross - rp
    end function tile_differences

    ! the rows (nrots, rt, m, pt) of a gathered tile's packed sums (m, 2rt, bins, pt)
    function gathered_rows( prod, rt, nrots ) result(raw)
        type(mlx_array), intent(in) :: prod
        integer,         intent(in) :: rt, nrots
        type(mlx_array) :: raw
        type(mlx_array) :: re, im
        re  = mlx_slice(prod, 2, 1, rt)
        im  = mlx_slice(prod, 2, rt + 1, 2 * rt)
        raw = mlx_irfft(mlx_permute(cmplx(re, im), [3, 2, 1, 4]), 1, n=nrots)
    end function gathered_rows

    ! the rows (nrots, rt, m) of packed sums (m, 2rt, bins): recombined to complex sums, then the inverse real
    ! transform over the bins
    function packed_rows( prod, rt, nrots ) result(raw)
        type(mlx_array), intent(in) :: prod
        integer,         intent(in) :: rt, nrots
        type(mlx_array) :: raw
        type(mlx_array) :: re, im
        re  = mlx_slice(prod, 2, 1, rt)
        im  = mlx_slice(prod, 2, rt + 1, 2 * rt)
        raw = mlx_irfft(mlx_permute(cmplx(re, im), [3, 2, 1]), 1, n=nrots)
    end function packed_rows

    ! the widths (candidates, pt) of a tile's candidate pairs (tl%sel) at their physical inverse temperatures: their
    ! rows gathered, the rows' mass relative to the physical mode's, negligible mass cut, summed over the rotations
    ! and counted for every cell the row stands for; the moments of the rows' shifts about the physical mode's
    ! shift, in the particle's axes
    function tile_widths( sh, tl, d, dmax, m ) result(sdev)
        type(rows_shared), intent(in) :: sh
        type(rows_tile),   intent(in) :: tl
        type(mlx_array),   intent(in) :: d, dmax, m
        type(mlx_array)           :: sdev
        type(mlx_array)           :: isel, sph, ds, dms, ms, vph, mph, jph, a, zero, w, dx, dy, w0, mx, my, w2
        real(real32), allocatable :: sp(:,:)
        integer                   :: shp(4), rtm, nud, pt, ns, b
        shp = d%shape()
        rtm = shp(2)
        nud = shp(3)
        pt  = shp(4)
        ns  = size(tl%sel, 1)
        allocate(sp(ns, pt))
        do b = 1, pt
            sp(:, b) = tl%sph(tl%sel(:, b), b)
        end do
        sph  = mlx_from(reshape(sp, [ns, 1, pt]))
        if( tl%whole )then
            ds  = d
            dms = dmax
            ms  = m
        else
            isel = mlx_from(reshape(int(tl%sel, int32), [ns, 1, pt]))
            ds   = mlx_take_along_dim(d, reshape(isel, [1, ns, 1, pt]), 2)
            dms  = mlx_take_along_dim(dmax, isel, 1)
            ms   = mlx_take_along_dim(m, isel, 1)
        endif
        vph  = sh%cp + sph * (dms - ms)
        mph  = maxval(vph, 2, keepdims=.true.)
        jph  = maxloc(vph, 2)
        a    = (reshape(sh%cp, [1, 1, nud, 1]) + reshape(sph, [1, ns, 1, pt]) * (ds - reshape(ms, [1, ns, 1, pt]))) - &
            &reshape(mph, [1, ns, 1, pt])
        zero = mlx_from(0._real32)
        w    = sum(merge(exp(a), zero, a > real(POLAR_MAP_LOG_CUT, real32)), 1) * sh%mult
        dx   = sh%ux - reshape(mlx_take(sh%uxflat, jph), [ns, 1, pt])
        dy   = sh%uy - reshape(mlx_take(sh%uyflat, jph), [ns, 1, pt])
        w0   = sum(w, 2)
        mx   = sum(w * dx, 2) / w0
        my   = sum(w * dy, 2) / w0
        w2   = sum(w * (dx * dx + dy * dy), 2) / w0
        sdev = sqrt(max(w2 - (mx * mx + my * my), 0._real32))
    end function tile_widths

end submodule mlxf_toy_polarft_workspace_shiftrows
