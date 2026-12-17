!@descr: the polar workspace's rows of shifted references about a cell (test only, device): every rotation's loss at each node of a patch of shifts, each cell's best node and rotation
! A node's row is the host scan's at that shift: the reference's half ring times the shift's phase, extended to the full
! ring and transformed, summed over shells against the particle's CTF terms, the reference's power from the memos (a
! shift leaves it unchanged), and one inverse transform a node, complex on the series' Hermitian extension (the real
! transform pairs columns, so a row's bits would depend on its neighbour). The centre's phase and the nodes' phases are
! applied in turn, so a tile reads the same node phases for every cell. A tile has one shape, the last cell repeated.
submodule (mlxf_toy_polarft_workspace) mlxf_toy_polarft_workspace_cellrows
use, intrinsic :: iso_fortran_env, only: int32
use mlxf,                          only: mlx_from, mlx_to, mlx_eval, mlx_fft, mlx_ifft, mlx_flip, real, mlx_take, &
                                         mlx_take_along_dim, mlx_slice, mlx_concatenate, mlx_broadcast_to, reshape, &
                                         conjg, cmplx, sum, cos, sin, max, minval, minloc
implicit none

! the loss added to a node that may not be its cell's best
real(real32), parameter :: BARRED = 1.e30_real32

contains

    module subroutine cell_rows( self, cr, t0, tn, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cell_rows),    intent(inout) :: cr
        integer,                  intent(in)    :: t0, tn
        integer,                  intent(out)   :: status
        type(mlx_array) :: ip, irs, ih, cx, cy, ox, oy, ax, ay, arg, s, c, cj, f, pc, cross, rs, rows, nmin, nrot
        type(mlx_array) :: best, rst, vat, sc, ser, back
        real(real32),   allocatable :: pen(:,:), vt(:,:,:), rt(:,:,:)
        integer(int32), allocatable :: bt(:), it(:,:)
        integer,        allocatable :: idx(:)
        integer :: np, nk, nr, nn, n, m, j, i
        status = 1
        np = self%cont%np
        nk = self%cont%nk
        nr = self%cont%nr
        nn = size(cr%offset, 2)
        n  = size(cr%iptcl)
        m  = min(tn, n - t0 + 1)
        allocate(idx(tn), pen(nn, tn), vt(1, nn, tn), bt(tn), it(1, tn))
        do j = 1, tn
            idx(j) = min(t0 + j - 1, n)
            do i = 1, nn
                pen(i, j) = merge(0._real32, BARRED, cr%allowed(i, idx(j)))
            end do
        end do
        ip  = mlx_from(cr%ient(1, idx))
        irs = mlx_from(cr%ient(2, idx))
        ih  = mlx_from(cr%ient(3, idx))
        cx  = reshape(mlx_from(cr%centre(1, idx)), [1, 1, 1, tn])
        cy  = reshape(mlx_from(cr%centre(2, idx)), [1, 1, 1, tn])
        ox  = reshape(mlx_from(cr%offset(1, :)), [1, 1, nn, 1])
        oy  = reshape(mlx_from(cr%offset(2, :)), [1, 1, nn, 1])
        ax  = reshape(self%cont%ax, [np, nk, 1, 1])
        ay  = reshape(self%cont%ay, [np, nk, 1, 1])
        ! the reference shifted to each cell's centre and the nodes' phases, each extended to the full ring before their
        ! product: one pass over a tile's copies in place of three
        arg = ax * cx + ay * cy
        s   = reshape(mlx_take(self%cont%refs, irs, dim=3), [np, nk, 1, tn]) * cmplx(cos(arg), sin(arg))
        cj  = conjg(s)
        s   = mlx_concatenate([s, cj], dim=1)
        arg = ax * ox + ay * oy
        c   = cmplx(cos(arg), sin(arg))
        cj  = conjg(c)
        c   = mlx_concatenate([c, cj], dim=1)
        f   = mlx_slice(mlx_fft(s * c, 1), 1, 1, np + 1)
        ! the series of the host's scan: the power's sums less twice the cross term's, shell by shell
        pc    = reshape(mlx_take(self%cont%pc, ip, dim=3), [np + 1, nk, 1, tn]) * &
            &reshape(mlx_take(self%cont%wk, ih, dim=2), [1, nk, 1, tn])
        cross = sum(conjg(f) * pc, dim=2)
        rs    = sum(conjg(mlx_take(self%cont%rt, irs, dim=3)) * mlx_take(self%cont%pw, ip, dim=3), dim=2)
        sc    = reshape(mlx_from(cr%scale(idx)), [1, 1, tn])
        ser   = reshape(rs, [np + 1, 1, tn]) - cross * 2._real32
        back  = conjg(mlx_flip(mlx_slice(ser, 1, 2, np), 1))
        rows  = real(mlx_ifft(mlx_concatenate([ser, back], dim=1), 1)) * sc + 1._real32
        rows  = max(rows, 0._real32)
        ! each node's best rotation, the best allowed node, and every node's loss at that node's rotation
        nmin = minval(rows, dim=1)
        nrot = minloc(rows, dim=1)
        best = minloc(nmin + mlx_from(pen), dim=1)
        rst  = mlx_take_along_dim(nrot, reshape(best, [1, tn]), 1)
        vat  = mlx_take_along_dim(rows, mlx_broadcast_to(reshape(rst, [1, 1, tn]), [1, nn, tn]), 1)
        if( cr%keep )then
            call mlx_eval([vat, best, rst, rows], status=status)
        else
            call mlx_eval([vat, best, rst], status=status)
        endif
        if( status /= 0 )then
            self%msg = 'polarft_calc: the rows of shifted references of a tile of cells failed'
            return
        endif
        call mlx_to(vt, vat, status=status)
        if( status == 0 ) call mlx_to(bt, best, status=status)
        if( status == 0 ) call mlx_to(it, rst, status=status)
        if( status /= 0 ) return
        cr%loss(:, t0:t0+m-1) = vt(1, :, 1:m)
        cr%node(t0:t0+m-1)    = bt(1:m)
        cr%irot(t0:t0+m-1)    = it(1, 1:m)
        if( .not. cr%keep ) return
        allocate(rt(nr, nn, tn))
        call mlx_to(rt, rows, status=status)
        if( status == 0 ) cr%rows(:, :, t0:t0+m-1) = rt(:, :, 1:m)
    end subroutine cell_rows

end submodule mlxf_toy_polarft_workspace_cellrows
