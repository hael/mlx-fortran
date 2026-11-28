!@descr: the toy reconstructor's graph form (test only): the insertion, compression and correction from library operations
! The insertion of a tile of plane copies, every array in the Fortran view: a pixel's data (npix, ncopies) gathered
! from the packed halves (the conjugate of the mate where k > 0); per axis the coordinate h r1 + k r2 (two rounded
! products and their sum), the base nint(loc) - 1 (half away from zero) and the three normalised weights (3, npix,
! ncopies); the 27 terms (3, 3, 3, npix, ncopies) as wx (wy wz) times 4 w c and w q, a pixel without data or with
! its three h taps negative masked to nothing; the terms added to the grids by scatter-add at their voxels.
submodule (mlxf_toy_reconstructor_workspace) mlxf_toy_reconstructor_workspace_graph
use mlxf,           only: mlx_take, mlx_scatter_add, mlx_astype, mlx_sign, floor, abs, max, sum, merge, conjg, real, &
                          aimag
use mlxf_test_defs, only: REC_DATA_TINY, REC_RHO_FLOOR, REC_GRAPH_TILE
implicit none

contains

    module subroutine insert_graph( self, cpl, qpl, rows, wts )
        class(reconstructor_workspace), intent(inout) :: self
        complex(real32),                intent(in)    :: cpl(:,:,:)
        real(real32),                   intent(in)    :: qpl(:,:,:), rows(:,:,:), wts(:)
        type(mlx_array)              :: cpd, qpd, cpix, qpix, ct, qt, r1, r2, loc, t0, x, qv, u, p, w, s, wx, wy, wz, &
                                        tx, ty, tz, valid, ww, v, terms, dterms, jj, jji, one, zc, zr, sc, dsc, pidx, &
                                        vflat
        integer(int32), allocatable :: pl(:)
        integer                     :: nb, nc, ns, j0, j1, ntile, a, jc, m, ncs
        call self%wait()
        nb  = size(cpl, 3)
        nc  = size(rows, 3)
        ns  = nc / nb
        cpd = reshape(mlx_from(cpl), [size(cpl, 1) * size(cpl, 2), nb])
        qpd = reshape(mlx_from(qpl), [size(qpl, 1) * size(qpl, 2), nb])
        cpix = mlx_take(cpd, self%pix_src, dim=1)
        cpix = merge(conjg(cpix), cpix, self%pix_conj)
        qpix = mlx_take(qpd, self%pix_src, dim=1)
        jj   = mlx_from([0._real32, 1._real32, 2._real32])
        jji  = mlx_from([0_int32, 1_int32, 2_int32])
        one  = mlx_from([1_int32])
        zc   = mlx_from([(0._real32, 0._real32)])
        zr   = mlx_from([0._real32])
        ntile = (nc + REC_GRAPH_TILE - 1) / REC_GRAPH_TILE
        do jc = 1, ntile
            j0  = 1 + (jc - 1) * REC_GRAPH_TILE
            j1  = min(nc, jc * REC_GRAPH_TILE)
            ncs = j1 - j0 + 1
            m   = 27 * self%npix * ncs
            pl  = int([(1 + (a - 1) / ns, a = j0, j1)], int32)
            pidx = mlx_from(pl)
            ct   = mlx_take(cpix, pidx, dim=2)
            qt   = mlx_take(qpix, pidx, dim=2)
            sc   = mlx_from(reshape(4._real32 * wts(j0:j1), [1, ncs]))
            dsc  = mlx_from(reshape(wts(j0:j1), [1, ncs]))
            valid = (abs(real(ct)) + abs(aimag(ct)) > REC_DATA_TINY) .or. (qt > REC_DATA_TINY)
            do a = 1, 3
                r1  = mlx_from(reshape(rows(1, a, j0:j1), [1, ncs]))
                r2  = mlx_from(reshape(rows(2, a, j0:j1), [1, ncs]))
                loc = self%pix_h * r1 + self%pix_k * r2
                t0  = mlx_sign(loc) * floor(abs(loc) + 0.5_real32) - 1._real32
                x   = (reshape(t0, [1, self%npix, ncs]) + jj) - reshape(loc, [1, self%npix, ncs])
                qv  = x * self%coef(NCOEF)
                u   = max(1._real32 - qv * qv, 0._real32)
                p   = u * self%coef(NCOEF-1) + self%coef(NCOEF-2)
                call horner(p, u, self%coef)
                w   = p * self%coef(NCOEF+1)
                s   = sum(w, dim=1)
                w   = w * reshape(1._real32 / s, [1, self%npix, ncs])
                select case( a )
                    case( 1 )
                        wx = reshape(w, [3, 1, 1, self%npix, ncs])
                        tx = mlx_astype(t0, MLX_DTYPES%int32)
                    case( 2 )
                        wy = reshape(w, [1, 3, 1, self%npix, ncs])
                        ty = mlx_astype(t0, MLX_DTYPES%int32)
                    case default
                        wz = reshape(w, [1, 1, 3, self%npix, ncs])
                        tz = mlx_astype(t0, MLX_DTYPES%int32)
                end select
            end do
            valid = valid .and. (tx + 2 >= 0)
            valid = reshape(valid, [1, 1, 1, self%npix, ncs])
            ww    = wx * (wy * wz)
            tx    = reshape(reshape(tx, [1, self%npix, ncs]) + jji + HALO_LOW, [3, 1, 1, self%npix, ncs])
            ty    = reshape(reshape(ty, [1, self%npix, ncs]) + jji + self%hk, [1, 3, 1, self%npix, ncs])
            tz    = reshape(reshape(tz, [1, self%npix, ncs]) + jji + self%hk, [1, 1, 3, self%npix, ncs])
            v     = tx + (ty + tz * self%nk) * self%nh + 1
            v     = merge(v, one, valid)
            terms  = reshape(ct * sc, [1, 1, 1, self%npix, ncs]) * ww
            terms  = merge(terms, zc, valid)
            dterms = reshape(qt * dsc, [1, 1, 1, self%npix, ncs]) * ww
            dterms = merge(dterms, zr, valid)
            vflat  = reshape(v, [m])
            self%num  = mlx_scatter_add(self%num, vflat, reshape(terms, [1, m]), 1)
            self%dens = mlx_scatter_add(self%dens, vflat, reshape(dterms, [1, m]), 1)
        end do
        call mlx_async_eval([self%num, self%dens])
        self%pending  = .true.
        self%l_packed = .false.
    end subroutine insert_graph

    ! the rest of the window's polynomial, p from its two leading terms: p u + c(j) for j = NCOEF - 3 .. 0
    subroutine horner( p, u, c )
        type(mlx_array), intent(inout) :: p
        type(mlx_array), intent(in)    :: u
        real(real32),    intent(in)    :: c(0:NCOEF+1)
        integer :: j
        do j = NCOEF - 3, 0, -1
            p = p * u + c(j)
        end do
    end subroutine horner

    module subroutine compress( self )
        class(reconstructor_workspace), intent(inout) :: self
        type(mlx_array) :: c, r, keep, zc, zr
        integer         :: st
        call self%wait()
        zc   = mlx_from([(0._real32, 0._real32)])
        zr   = mlx_from([0._real32])
        c    = mlx_take(self%num, self%cmap)
        r    = mlx_take(self%dens, self%cmap)
        c    = merge(conjg(c), c, self%cconj)
        keep = (abs(c) >= REC_DATA_TINY) .or. (r > REC_DATA_TINY)
        self%cmat = merge(c, zc, abs(c) >= REC_DATA_TINY)
        self%rho  = merge(r, zr, keep)
        call mlx_eval([self%cmat, self%rho], status=st)
        self%l_packed = st == 0
        if( st /= 0 ) self%msg = 'reconstructor%compress_exp: refused: the stored half did not evaluate'
    end subroutine compress

    module subroutine correct( self )
        class(reconstructor_workspace), intent(inout) :: self
        type(mlx_array) :: zc
        integer         :: st
        zc = mlx_from([(0._real32, 0._real32)])
        self%cmat = merge(self%cmat / self%rho, zc, self%shell .and. (abs(self%rho) > REC_RHO_FLOOR))
        call mlx_eval(self%cmat, status=st)
        if( st /= 0 ) self%msg = 'reconstructor%sampl_dens_correct: refused: the correction did not evaluate'
    end subroutine correct

end submodule mlxf_toy_reconstructor_workspace_graph
