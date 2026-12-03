!@descr: two-device checks of gathers, scatters, section updates, searches and unique values against Fortran loops
! The fixture is a (2, 3, 4) array whose element (i, j, k) holds i + 10 j + 100 k, so that every result names the
! elements it took. Indices and positions are 1-based in every call; shapes and values are exact. The clamp of
! indices inside a graph is held to the host's clip and verdict for every integer kind, and inside a compiled
! function to the edge elements it must read.
module mlxf_ops_index_tester
use, intrinsic :: iso_c_binding,   only: c_bool
use, intrinsic :: iso_fortran_env, only: int8, int16, int32, int64, real32
use mlxf,            only: mlx_array, mlx_from, mlx_to, mlx_set_default_device, mlx_default_device, MLX_DTYPES, &
                           mlx_astype, reshape, mlx_take, mlx_take_along_dim, mlx_gather, mlx_scatter, mlx_scatter_add, &
                           mlx_scatter_max, mlx_scatter_min, mlx_scatter_prod, mlx_put_along_dim, mlx_masked_scatter, &
                           mlx_searchsorted, mlx_unique, mlx_slice, mlx_slice_update, mlx_slice_update_add, &
                           mlx_slice_update_max, mlx_slice_update_min, mlx_slice_update_prod, mlx_check_indices, &
                           mlx_last_error, mlx_zeros, mlx_clamp_indices, mlx_clip, mlx_item, mlx_eval, mlx_live_count, &
                           mlx_built_since_eval, mlx_function, mlx_compile, all
use mlxf_test_utils, only: assert_true, assert_int, test_devices, device_name, bits_equal
implicit none
private
public :: run_all_ops_index_tests

integer, parameter :: N1 = 2, N2 = 3, N3 = 4

contains

    subroutine run_all_ops_index_tests
        integer, allocatable :: devs(:)
        integer              :: i, original
        write(*,'(a)') '**** running all ops_index tests ****'
        call test_devices(devs)
        original = mlx_default_device()
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            write(*,'(a)') '  on the '//device_name(devs(i))
            call test_examples
            call test_take_and_gather
            call test_scatter
            call test_along_dim
            call test_section_updates
            call test_search_and_unique
            call test_index_check
            call test_slice_update_one_dim
            call test_clamp_indices
            call test_clamp_lazy
            call test_clamp_compiled
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_ops_index_tests

    ! mlx_check_indices against the exact accept/reject matrix: elements and slab starts, every integer kind, empty
    ! lists and extents, duplicates, dimension lists, refused kinds, overflow-prone values; the message names the
    ! problem; a refused index never reaches the operation, and the unchecked operations stay unchecked and lazy
    subroutine test_index_check
        type(mlx_array)               :: x, idx, r, lists(2), slabs(2)
        real(real32)                  :: y(2)
        integer                       :: st
        character(len=:), allocatable :: msg
        write(*,'(a)') 'test_index_check'
        x = mlx_from([10._real32, 20._real32, 30._real32, 40._real32, 50._real32])
        ! elements of an extent of 5
        call accept(mlx_from([1]), 5, 'the first index, 1')
        call accept(mlx_from([5]), 5, 'the last index, 5')
        call accept(mlx_from([1, 5, 3, 3, 1]), 5, 'duplicates')
        call accept(mlx_from(reshape([2, 4, 1, 5], [2, 2])), 5, 'a (2, 2) array of indices')
        call refuse(mlx_from([0]), 5, 'index 0, which the operations wrap', 'below 1: 0')
        call refuse(mlx_from([3, -1]), 5, 'a negative index', 'below 1: -1')
        call refuse(mlx_from([1, 6]), 5, 'extent + 1', 'above 5: 6')
        call refuse(mlx_from([huge(1_int32)]), 5, 'the largest int32', 'above 5')
        call refuse(mlx_from([2_int64**40]), 5, 'int64 2**40', 'above 5')
        call refuse(mlx_from([-huge(1_int64)-1_int64]), 5, 'the smallest int64', 'below 1')
        call accept(mlx_from([5_int8]), 5, 'an int8 index')
        call refuse(mlx_from([0_int16]), 5, 'an int16 index 0', 'below 1')
        call accept(mlx_astype(mlx_from([5]), MLX_DTYPES%uint8), 5, 'a uint8 index')
        call refuse(mlx_astype(mlx_from([255]), MLX_DTYPES%uint8), 5, 'uint8 255', 'above 5: 255')
        call refuse(mlx_astype(mlx_from([4000000000_int64]), MLX_DTYPES%uint32), 5, 'uint32 4e9', 'above 5: 4000000000')
        call accept(mlx_astype(mlx_from([3_int64]), MLX_DTYPES%uint64), 5, 'a uint64 index')
        call refuse(mlx_astype(mlx_from([-huge(1_int64)-1_int64]), MLX_DTYPES%uint64), 5, 'uint64 2**63', '2**62')
        call accept(mlx_zeros([0], MLX_DTYPES%int32), 5, 'an empty list of indices')
        call accept(mlx_zeros([0], MLX_DTYPES%int32), 0, 'an empty list into an empty extent')
        call refuse(mlx_from([1]), 0, 'an index into an extent of 0', 'extent of 0')
        call refuse(mlx_from([1]), -1, 'a negative extent', 'negative')
        call refuse(mlx_from([1._real32]), 5, 'float32 indices', 'not an integer array')
        call refuse(mlx_from([1]) > 0._real32, 5, 'boolean indices', 'not an integer array')
        ! slab starts: extent 5, slabs of 2
        call mlx_check_indices(mlx_from([1, 4]), 5, 2, st)
        call assert_int(0, st, 'slab starts 1 and 4 of 2 in 5: the last slab ends at the boundary')
        call mlx_check_indices(mlx_from([5]), 5, 2, st)
        msg = mlx_last_error()
        call assert_true(st /= 0 .and. index(msg, 'slab start is above 4: 5') > 0, &
            &'a slab of 2 starting at 5 in 5 ends one past it: refused')
        call mlx_check_indices(mlx_from([0]), 5, 2, st)
        call assert_true(st /= 0, 'a slab start 0: refused')
        call mlx_check_indices(mlx_from([1]), 5, 6, st)
        msg = mlx_last_error()
        call assert_true(st /= 0 .and. index(msg, 'slab size 6 is above the extent 5') > 0, &
            &'a slab larger than the extent: refused')
        call mlx_check_indices(mlx_from([1]), 5, 0, st)
        call assert_true(st /= 0, 'a slab of 0: refused')
        call mlx_check_indices(mlx_from([1]), 5, 5, st)
        call assert_int(0, st, 'a slab of the whole extent at 1')
        call mlx_check_indices(mlx_from([2]), 5, 5, st)
        call assert_true(st /= 0, 'a slab of the whole extent at 2: refused')
        call mlx_check_indices(mlx_from([int(huge(1_int32), int64)]), huge(1_int32), 1, st)
        call assert_int(0, st, 'the last start of the largest default-integer extent, no overflow')
        call mlx_check_indices(mlx_from([int(huge(1_int32), int64)+1_int64]), huge(1_int32), 1, st)
        call assert_true(st /= 0, 'one past it: refused')
        call mlx_check_indices(mlx_from([huge(1_int64)]), huge(1_int32), huge(1_int32), st)
        call assert_true(st /= 0, 'the largest int64 as a start: refused')
        ! lists of dimensions
        lists(1) = mlx_from([1, 5])
        lists(2) = mlx_from([3, 1])
        call mlx_check_indices(lists, [5, 3], st)
        call assert_int(0, st, 'two index arrays, each within its own extent')
        lists(2) = mlx_from([4])
        call mlx_check_indices(lists, [5, 3], st)
        msg = mlx_last_error()
        call assert_true(st /= 0 .and. index(msg, 'index array 2') > 0, &
            &'the second outside its extent: refused, the message names it')
        call mlx_check_indices(lists, [5], st)
        call assert_true(st /= 0, 'a list with one extent short: refused')
        slabs(1) = mlx_from([1, 3])
        slabs(2) = mlx_from([2])
        call mlx_check_indices(slabs, [4, 3], [2, 2], st)
        call assert_int(0, st, 'two arrays of slab starts, each within its own extent')
        call mlx_check_indices(slabs, [4, 2], [2, 2], st)
        msg = mlx_last_error()
        call assert_true(st /= 0 .and. index(msg, 'index array 2') > 0, 'the second one past: refused')
        ! a refused index never reaches the operation: the guard that index 100000000 would have crashed on the CPU
        idx = mlx_from([100000000])
        call mlx_check_indices(idx, 5, st)
        if( st == 0 ) r = mlx_take(x, idx)
        call assert_true(st /= 0, 'index 100000000 is refused before mlx_take')
        idx = mlx_from([5, 1])
        call mlx_check_indices(idx, 5, st)
        if( st == 0 )then
            r = mlx_take(x, idx)
            call mlx_to(y, r)
        endif
        call assert_true(st == 0 .and. all(abs(y-[50._real32, 10._real32]) <= 0._real32), &
            &'accepted indices, reused unchanged, take the elements they name')
        ! the unchecked route is unchanged: index 0 still wraps, and a far index builds a graph without a check
        r = mlx_take(x, mlx_from([0, 1]))
        call mlx_to(y, r)
        call assert_true(all(abs(y-[50._real32, 10._real32]) <= 0._real32), 'mlx_take still wraps index 0 unchecked')
        r = mlx_take(x, mlx_from([100000000]))
        call assert_true(all(r%shape() == [1]), 'and builds a take of a far index lazily, without evaluating it')
        call r%kill()

    contains

        subroutine accept( indices, extent, label )
            type(mlx_array),  intent(in) :: indices
            integer,          intent(in) :: extent
            character(len=*), intent(in) :: label
            call mlx_check_indices(indices, extent, st)
            call assert_int(0, st, 'accepted: '//label)
        end subroutine accept

        subroutine refuse( indices, extent, label, reason )
            type(mlx_array),  intent(in) :: indices
            integer,          intent(in) :: extent
            character(len=*), intent(in) :: label, reason
            call mlx_check_indices(indices, extent, st)
            call assert_true(st /= 0, 'refused: '//label)
            call assert_true(index(mlx_last_error(), reason) > 0, 'with the reason "'//reason//'": '//mlx_last_error())
        end subroutine refuse

    end subroutine test_index_check

    ! element (i, j, k) is i + 10 j + 100 k
    subroutine fixture( x )
        real(real32), intent(out) :: x(N1, N2, N3)
        integer :: i, j, k
        do k = 1, N3
            do j = 1, N2
                do i = 1, N1
                    x(i, j, k) = real(i+10*j+100*k, real32)
                end do
            end do
        end do
    end subroutine fixture

    ! r has Fortran shape wshape and, in array element order, the values wflat
    subroutine expect( r, wshape, wflat, label )
        type(mlx_array),  intent(in) :: r
        integer,          intent(in) :: wshape(:)
        real(real32),     intent(in) :: wflat(:)
        character(len=*), intent(in) :: label
        type(mlx_array)      :: flat, f32
        real(real32)         :: y(size(wflat))
        integer, allocatable :: got(:)
        logical              :: same
        got = r%shape()
        same = size(got) == size(wshape)
        if( same ) same = all(got == wshape)
        if( same ) same = product(wshape) == size(wflat)
        if( same )then
            flat = reshape(r, [size(wflat)])
            f32 = mlx_astype(flat, MLX_DTYPES%float32)
            call mlx_to(y, f32)
            same = all(abs(y-wflat) <= 0._real32)
        endif
        call assert_true(same, label)
    end subroutine expect

    ! mlx_take without a dimension, mlx_gather with one and with two index arrays, the dynamic mlx_slice
    subroutine test_take_and_gather
        type(mlx_array) :: a, idx, jdx, r, start, wide
        real(real32)    :: x(N1, N2, N3), pair(1, 1, 4, 2), flat(N1*N2*N3)
        integer         :: p
        write(*,'(a)') 'test_take_and_gather'
        call fixture(x)
        a = mlx_from(x)
        flat = reshape(x, [size(x)])
        idx = mlx_from(reshape([1_int32, 24_int32, 3_int32, 8_int32, 8_int32, 13_int32], [3, 2]))
        r = mlx_take(a, idx)
        call expect(r, [3, 2], flat([1, 24, 3, 8, 8, 13]), &
            &'mlx_take(a, indices) takes 1-based positions in array element order and has the indices'' shape')
        wide = mlx_astype(idx, MLX_DTYPES%int64)
        r = mlx_take(a, wide)
        call expect(r, [3, 2], flat([1, 24, 3, 8, 8, 13]), 'mlx_take takes int64 positions')
        wide = mlx_astype(idx, MLX_DTYPES%uint64)
        r = mlx_take(a, wide)
        call expect(r, [3, 2], flat([1, 24, 3, 8, 8, 13]), 'mlx_take takes uint64 positions, shifted as signed integers')
        wide = mlx_astype(idx, MLX_DTYPES%uint8)
        r = mlx_take(a, wide)
        call expect(r, [3, 2], flat([1, 24, 3, 8, 8, 13]), 'mlx_take takes uint8 positions')
        idx = mlx_from(reshape([4_int32, 2_int32, 1_int32, 1_int32, 3_int32, 4_int32], [3, 2]))
        r = mlx_take(a, idx, 3)
        call expect(r, [N1, N2, 3, 2], [x(:, :, 4), x(:, :, 2), x(:, :, 1), x(:, :, 1), x(:, :, 3), x(:, :, 4)], &
            &'mlx_take(a, indices, 3) puts the indices'' (3, 2) shape in place of dimension 3')
        idx = mlx_from([4_int32, 2_int32])
        r = mlx_gather(a, idx, 3, [N1, N2, 1])
        call expect(r, [N1, N2, 1, 2], [x(:, :, 4), x(:, :, 2)], &
            &'mlx_gather(a, indices, 3, sizes): slabs a(:, :, k:k) at 1-based k, the indices'' shape last')
        idx = mlx_from([1_int32, 3_int32])
        r = mlx_gather(a, idx, 3, [N1, N2, 2])
        call expect(r, [N1, N2, 2, 2], [x(:, :, 1), x(:, :, 2), x(:, :, 3), x(:, :, 4)], &
            &'mlx_gather with a slice size of 2 takes a(:, :, k:k+1) for each k')
        idx = mlx_from([2_int32, 1_int32])
        jdx = mlx_from([3_int32, 2_int32])
        r = mlx_gather(a, [idx, jdx], [1, 2], [1, 1, N3])
        do p = 1, 2
            pair(1, 1, :, p) = x(merge(2, 1, p == 1), merge(3, 2, p == 1), :)
        end do
        call expect(r, [1, 1, N3, 2], reshape(pair, [2*N3]), &
            &'mlx_gather(a, [i, j], [1, 2], sizes) takes a(i(p):i(p), j(p):j(p), :) for each p')
        start = mlx_from([2_int32, 3_int32])
        r = mlx_slice(a, start, [2, 3], [N1, 2, 2])
        call expect(r, [N1, 2, 2], reshape(x(:, 2:3, 3:4), [N1*4]), &
            &'mlx_slice(a, start, dims, sizes) starts at 1-based positions held by an array of the graph')
        start = mlx_from([2_int32])
        r = mlx_slice(a, start, [1], [1, N2, N3])
        call expect(r, [1, N2, N3], reshape(x(2:2, :, :), [N2*N3]), 'mlx_slice(a, start, [1], sizes) starts along dimension 1')
    end subroutine test_take_and_gather

    ! mlx_scatter and its add, max, min and prod forms, with one and with two index arrays
    subroutine test_scatter
        type(mlx_array) :: a, idx, jdx, upd, r
        real(real32)    :: x(N1, N2, N3), want(N1, N2, N3), u(N1, N2, 1, 2), v(1, 1, N3, 2)
        write(*,'(a)') 'test_scatter'
        call fixture(x)
        a = mlx_from(x)
        u(:, :, 1, 1) = 1000._real32+x(:, :, 1)
        u(:, :, 1, 2) = x(:, :, 1)-2000._real32
        upd = mlx_from(u)
        idx = mlx_from([4_int32, 2_int32])
        r = mlx_scatter(a, idx, upd, 3)
        want = x
        want(:, :, 4) = u(:, :, 1, 1)
        want(:, :, 2) = u(:, :, 1, 2)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_scatter(a, indices, updates, 3) writes updates(:, :, 1, p) to a(:, :, indices(p))')
        idx = mlx_from([4_int32, 4_int32])
        r = mlx_scatter_add(a, idx, upd, 3)
        want = x
        want(:, :, 4) = x(:, :, 4)+u(:, :, 1, 1)+u(:, :, 1, 2)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), 'mlx_scatter_add accumulates the updates of a repeated position')
        idx = mlx_from([4_int32, 1_int32])
        r = mlx_scatter_max(a, idx, upd, 3)
        want = x
        want(:, :, 4) = max(x(:, :, 4), u(:, :, 1, 1))
        want(:, :, 1) = max(x(:, :, 1), u(:, :, 1, 2))
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_scatter_max keeps the larger of the element and its update: one slab replaced, one kept')
        r = mlx_scatter_min(a, idx, upd, 3)
        want = x
        want(:, :, 4) = min(x(:, :, 4), u(:, :, 1, 1))
        want(:, :, 1) = min(x(:, :, 1), u(:, :, 1, 2))
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_scatter_min keeps the smaller of the element and its update: the other slab replaced')
        u = 2._real32
        u(:, :, 1, 2) = 3._real32
        upd = mlx_from(u)
        r = mlx_scatter_prod(a, idx, upd, 3)
        want = x
        want(:, :, 4) = 2._real32*x(:, :, 4)
        want(:, :, 1) = 3._real32*x(:, :, 1)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), 'mlx_scatter_prod multiplies the element by its update')
        idx = mlx_from([2_int32, 1_int32])
        jdx = mlx_from([3_int32, 2_int32])
        v(1, 1, :, 1) = [1._real32, 2._real32, 3._real32, 4._real32]
        v(1, 1, :, 2) = [5000._real32, 6000._real32, 7000._real32, 8000._real32]
        upd = mlx_from(v)
        r = mlx_scatter(a, [idx, jdx], upd, [1, 2])
        want = x
        want(2, 3, :) = v(1, 1, :, 1)
        want(1, 2, :) = v(1, 1, :, 2)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_scatter(a, [i, j], updates, [1, 2]) writes updates(1, 1, :, p) to a(i(p), j(p), :)')
        r = mlx_scatter_add(a, [idx, jdx], upd, [1, 2])
        want = x
        want(2, 3, :) = x(2, 3, :)+v(1, 1, :, 1)
        want(1, 2, :) = x(1, 2, :)+v(1, 1, :, 2)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), 'mlx_scatter_add with two index arrays adds at (i(p), j(p), :)')
        r = mlx_scatter_max(a, [idx, jdx], upd, [1, 2])
        want = x
        want(1, 2, :) = v(1, 1, :, 2)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_scatter_max with two index arrays replaces a(i(2), j(2), :) by the larger updates and keeps a(i(1), j(1), :)')
        r = mlx_scatter_min(a, [idx, jdx], upd, [1, 2])
        want = x
        want(2, 3, :) = v(1, 1, :, 1)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_scatter_min with two index arrays replaces a(i(1), j(1), :) by the smaller updates and keeps a(i(2), j(2), :)')
        r = mlx_scatter_prod(a, [idx, jdx], upd, [1, 2])
        want = x
        want(2, 3, :) = x(2, 3, :)*v(1, 1, :, 1)
        want(1, 2, :) = x(1, 2, :)*v(1, 1, :, 2)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), 'mlx_scatter_prod with two index arrays multiplies at (i(p), j(p), :)')
    end subroutine test_scatter

    ! mlx_put_along_dim and the element-wise form of mlx_scatter_add, the inverses of mlx_take_along_dim
    subroutine test_along_dim
        type(mlx_array) :: a, idx, vals, r, back
        real(real32)    :: x(N1, N2, N3), want(N1, N2, N3), val(N1, 1, N3)
        integer(int32)  :: pos(N1, 1, N3)
        integer         :: i, k
        write(*,'(a)') 'test_along_dim'
        call fixture(x)
        a = mlx_from(x)
        want = x
        do k = 1, N3
            do i = 1, N1
                pos(i, 1, k) = int(mod(i+k, N2)+1, int32)
                val(i, 1, k) = real(-(i+10*k), real32)
                want(i, pos(i, 1, k), k) = val(i, 1, k)
            end do
        end do
        idx = mlx_from(pos)
        vals = mlx_from(val)
        r = mlx_put_along_dim(a, idx, vals, 2)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_put_along_dim(a, indices, values, 2) writes values(i, 1, k) to a(i, indices(i, 1, k), k)')
        back = mlx_take_along_dim(r, idx, 2)
        call expect(back, [N1, 1, N3], reshape(val, [N1*N3]), 'mlx_take_along_dim reads back what mlx_put_along_dim wrote')
        r = mlx_scatter_add(a, idx, vals, 2)
        do k = 1, N3
            do i = 1, N1
                want(i, pos(i, 1, k), k) = x(i, pos(i, 1, k), k)+val(i, 1, k)
            end do
        end do
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_scatter_add with indices of a''s rank adds values(i, 1, k) to a(i, indices(i, 1, k), k)')
    end subroutine test_along_dim

    ! mlx_slice_update and its add, max, min and prod forms; the dynamic form; mlx_masked_scatter
    subroutine test_section_updates
        type(mlx_array) :: a, upd, r, start, mask, src
        real(real32)    :: x(N1, N2, N3), want(N1, N2, N3), u(N1, 2, 2)
        logical(c_bool) :: m(N1, N2, N3)
        integer         :: i, j, k, n
        write(*,'(a)') 'test_section_updates'
        call fixture(x)
        a = mlx_from(x)
        do k = 1, 2
            do j = 1, 2
                do i = 1, N1
                    u(i, j, k) = real(200*k+20*j+i, real32)
                end do
            end do
        end do
        upd = mlx_from(u)
        r = mlx_slice_update(a, upd, [1, 2, 3], [N1, 3, 4])
        want = x
        want(:, 2:3, 3:4) = u
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), 'mlx_slice_update writes the section a(:, 2:3, 3:4), bounds as mlx_slice')
        r = mlx_slice_update(a, upd, [1, 1, 1], [N1, 3, 3], stride=[1, 2, 2])
        want = x
        want(:, 1:3:2, 1:3:2) = u
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), 'mlx_slice_update with strides writes a(:, 1:3:2, 1:3:2)')
        r = mlx_slice_update_add(a, upd, [1, 2, 3], [N1, 3, 4])
        want = x
        want(:, 2:3, 3:4) = x(:, 2:3, 3:4)+u
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), 'mlx_slice_update_add adds to the section')
        r = mlx_slice_update_max(a, upd, [1, 2, 3], [N1, 3, 4])
        want = x
        want(:, 2:3, 3:4) = max(x(:, 2:3, 3:4), u)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), 'mlx_slice_update_max keeps the larger in the section')
        r = mlx_slice_update_min(a, upd, [1, 2, 3], [N1, 3, 4])
        want = x
        want(:, 2:3, 3:4) = min(x(:, 2:3, 3:4), u)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), 'mlx_slice_update_min keeps the smaller in the section')
        upd = mlx_from(reshape([2._real32, 3._real32], [N1]))
        r = mlx_slice_update_prod(a, upd, [1, 2, 3], [N1, 3, 4])
        want = x
        want(1, 2:3, 3:4) = 2._real32*x(1, 2:3, 3:4)
        want(2, 2:3, 3:4) = 3._real32*x(2, 2:3, 3:4)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_slice_update_prod multiplies the section; an update of shape (n1) broadcasts along dimension 1')
        upd = mlx_from(u)
        start = mlx_from([2_int32, 3_int32])
        r = mlx_slice_update(a, upd, start, [2, 3])
        want = x
        want(:, 2:3, 3:4) = u
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_slice_update(a, update, start, dims) writes from 1-based positions held by an array of the graph')
        m = x > 250._real32 .and. mod(nint(x), 2) == 1
        n = count(m)
        mask = mlx_from(m)
        src = mlx_from([(real(-i, real32), i=1, n)])
        r = mlx_masked_scatter(a, mask, src)
        want = unpack([(real(-i, real32), i=1, n)], logical(m), x)
        call expect(r, [N1, N2, N3], reshape(want, [size(x)]), &
            &'mlx_masked_scatter fills the true elements, in array element order, with the elements of src')
    end subroutine test_section_updates

    ! mlx_searchsorted (positions 1 to n + 1, both sides) and mlx_unique (values, first positions, slots, counts)
    subroutine test_search_and_unique
        type(mlx_array)              :: s, v, r, a, fill
        type(mlx_array), allocatable :: res(:)
        real(real32)                 :: x(2, 4)
        logical                      :: ok
        write(*,'(a)') 'test_search_and_unique'
        s = mlx_from([1._real32, 2._real32, 2._real32, 3._real32])
        v = mlx_from([0._real32, 2._real32, 4._real32, 2.5_real32])
        r = mlx_searchsorted(s, v)
        call assert_int(MLX_DTYPES%int32, r%kind(), 'mlx_searchsorted gives int32 positions')
        call expect(r, [4], [1._real32, 2._real32, 5._real32, 4._real32], &
            &'mlx_searchsorted gives 1-based positions from 1 to n + 1, before equal elements by default')
        r = mlx_searchsorted(s, v, side='right')
        call expect(r, [4], [1._real32, 4._real32, 5._real32, 4._real32], 'mlx_searchsorted(side=''right'') is after equal elements')
        v = mlx_from(reshape([2._real32, 0._real32, 3._real32, 9._real32], [2, 2]))
        r = mlx_searchsorted(s, v, side='left')
        call expect(r, [2, 2], [2._real32, 1._real32, 4._real32, 5._real32], 'mlx_searchsorted has the values'' shape')
        x = reshape([5._real32, 3._real32, 5._real32, 9._real32, 3._real32, 3._real32, 9._real32, 5._real32], [2, 4])
        a = mlx_from(x)
        call mlx_unique(a, 3, res)
        ok = size(res) == 4
        call assert_true(ok, 'mlx_unique returns values, first positions, slots and counts')
        if( ok )then
            call expect(res(1), [3], [3._real32, 5._real32, 9._real32], 'mlx_unique: results(1) is the distinct values, ascending')
            call expect(res(2), [3], [2._real32, 1._real32, 4._real32], &
                &'mlx_unique: results(2) is the 1-based position in array element order of each first occurrence')
            call assert_int(MLX_DTYPES%int32, res(2)%kind(), 'mlx_unique gives int32 positions')
            call expect(res(3), [2, 4], [2._real32, 1._real32, 2._real32, 3._real32, 1._real32, 1._real32, 3._real32, &
                &2._real32], 'mlx_unique: results(3) has a''s shape and holds the 1-based slot of each element')
            call expect(res(4), [3], [3._real32, 3._real32, 2._real32], 'mlx_unique: results(4) is the count of each value')
        endif
        fill = mlx_from(-1._real32)
        call mlx_unique(a, 5, res, fill=fill)
        ok = size(res) == 4
        call assert_true(ok, 'mlx_unique with more slots than values returns four results')
        if( ok )then
            call expect(res(1), [5], [3._real32, 5._real32, 9._real32, -1._real32, -1._real32], &
                &'mlx_unique pads the unused slots with fill')
            call expect(res(4), [5], [3._real32, 3._real32, 2._real32, 0._real32, 0._real32], 'mlx_unique counts zero in an unused slot')
        endif
    end subroutine test_search_and_unique

    ! the one-dimension form of mlx_slice_update against the full form, bit for bit: ranks 1 to 4, every dimension,
    ! the bounds at both ends
    subroutine test_slice_update_one_dim
        integer,      parameter   :: EXT(4) = [5, 4, 3, 2]
        type(mlx_array)           :: a, u, r1, r2
        real(real32), allocatable :: x(:), w(:), y1(:), y2(:)
        integer,      allocatable :: lo(:), hi(:), us(:)
        integer                   :: rk, d, e, c, k
        integer                   :: cl(4), ch(4)
        logical                   :: same
        write(*,'(a)') 'test_slice_update_one_dim'
        do rk = 1, 4
            x = [(real(k, real32) * 0.5_real32, k = 1, product(EXT(1:rk)))]
            a = reshape(mlx_from(x), EXT(1:rk))
            do d = 1, rk
                e  = EXT(d)
                cl = [1, 1, e, 2]
                ch = [e, 1, e, e]
                same = .true.
                do c = 1, size(cl)
                    lo = [(1, k = 1, rk)]
                    hi = EXT(1:rk)
                    lo(d) = cl(c)
                    hi(d) = ch(c)
                    us = hi - lo + 1
                    w = [(-real(k, real32), k = 1, product(us))]
                    u = reshape(mlx_from(w), us)
                    r1 = mlx_slice_update(a, u, d, cl(c), ch(c))
                    r2 = mlx_slice_update(a, u, lo, hi)
                    allocate(y1(size(x)), y2(size(x)))
                    call mlx_to(y1, r1)
                    call mlx_to(y2, r2)
                    if( any(transfer(y1, 1_int32, size(y1)) /= transfer(y2, 1_int32, size(y2))) ) same = .false.
                    if( r1%ndim() /= rk ) same = .false.
                    deallocate(y1, y2)
                end do
                call assert_true(same, 'mlx_slice_update(a, u, dim, lower, upper) is the full form bit for bit, '//&
                    &'rank '//char(48+rk)//', dimension '//char(48+d))
            end do
        end do
    end subroutine test_slice_update_one_dim

    ! the examples of the reference for sections written and indexed reads and writes, each followed by the
    ! assertions that hold it
    subroutine test_examples
        type(mlx_array) :: a, r
        real(real32)    :: x(3, 4), z(3, 2), w(3, 4), g(3, 1, 2), u(3, 1, 2), s(3, 4)
        type(mlx_array) :: k, ok
        real(real32)    :: v(5), t(3)
        logical(c_bool) :: in_range
        integer         :: i
        write(*,'(a)') 'test_examples'
        x = reshape([(real(i, real32), i = 1, 12)], [3, 4])
        v = [10._real32, 20._real32, 30._real32, 40._real32, 50._real32]
        !@example mlx_clamp_indices
        ! indices computed in a graph, limited to 1 through 5 before a take from v of 5 elements: an index outside
        ! reads the edge element instead of memory outside v, and in_range says whether any index was changed
        call mlx_clamp_indices(mlx_from([0, 3, 9]), 5, k, ok)
        r = mlx_take(mlx_from(v), k)
        call mlx_to(t, r)
        call mlx_item(ok, in_range)
        !@endexample
        call assert_true(all(bits_equal(t, [10._real32, 30._real32, 50._real32])) .and. .not. logical(in_range), &
            &'the example of mlx_clamp_indices')
        z = -1._real32
        u = 10._real32
        !@example mlx_slice_update
        ! x with columns 2 to 3 replaced: w is x with w(:, 2:3) = z; x is (3, 4), z is (3, 2)
        a = mlx_from(x)
        r = mlx_slice_update(a, mlx_from(z), 2, 2, 3)
        call mlx_to(w, r)
        !@endexample
        call assert_true(all(bits_equal(w(:, [1, 4]), x(:, [1, 4]))) .and. all(bits_equal(w(:, 2:3), z)), 'the example of mlx_slice_update')
        !@example mlx_gather
        ! slabs a(:, k:k) at one-based k = 4 and 2 along dimension 2, the indices' shape last: g(:, 1, p) is
        ! x(:, k(p)), of shape (3, 1, 2)
        r = mlx_gather(a, mlx_from([4, 2]), 2, [3, 1])
        call mlx_to(g, r)
        !@endexample
        call assert_true(all(bits_equal(g(:, 1, 1), x(:, 4))) .and. all(bits_equal(g(:, 1, 2), x(:, 2))), 'the example of mlx_gather')
        !@example mlx_scatter_add
        ! updates(:, 1, p) added to a(:, k(p)) along dimension 2; a repeated position accumulates: s is x with
        ! s(:, 4) = x(:, 4) + u(:, 1, 1) + u(:, 1, 2), u of shape (3, 1, 2)
        r = mlx_scatter_add(a, mlx_from([4, 4]), mlx_from(u), 2)
        call mlx_to(s, r)
        !@endexample
        call assert_true(all(bits_equal(s(:, 1:3), x(:, 1:3))) .and. all(bits_equal(s(:, 4), x(:, 4) + 20._real32)), &
            &'the example of mlx_scatter_add')
    end subroutine test_examples

    ! mlx_clamp_indices against the host's clip to 1 through extent - size + 1 and its verdict, for the eight
    ! integer kinds, ranks 0 to 3, slab sizes 1 and 3 and indices below, inside and above the range; a narrow kind
    ! whose largest value is below the last start keeps its values; the result equals the recipe written out with
    ! mlx_clip and two comparisons
    subroutine test_clamp_indices
        integer,          parameter   :: KINDS(8) = [MLX_DTYPES%int8, MLX_DTYPES%int16, MLX_DTYPES%int32, MLX_DTYPES%int64, &
            &MLX_DTYPES%uint8, MLX_DTYPES%uint16, MLX_DTYPES%uint32, MLX_DTYPES%uint64]
        integer,          parameter   :: EXTENT = 10
        character(len=6), parameter   :: NAMES(8) = [character(len=6) :: 'int8', 'int16', 'int32', 'int64', 'uint8', &
            &'uint16', 'uint32', 'uint64']
        integer(int64),   allocatable :: pool(:)
        integer(int64)                :: h(8)
        integer                       :: kk, sz, rank, upper, n, which
        type(mlx_array)               :: idx, clamped, in_range, recipe
        integer(int64)                :: got(8)
        logical(c_bool)               :: flag, low_ok, high_ok
        write(*,'(a)') 'test_clamp_indices'
        do kk = 1, size(KINDS)
            do sz = 1, 3, 2
                upper = EXTENT-sz+1
                if( kk <= 4 )then
                    pool = [-5_int64, 0_int64, 1_int64, 4_int64, int(upper, int64), int(upper+1, int64), 100_int64]
                else
                    pool = [0_int64, 1_int64, 4_int64, int(upper, int64), int(upper+1, int64), 200_int64]
                endif
                ! rank 0: an index below, one inside and one above the range
                do which = 1, 3
                    select case( which )
                        case(1)
                            h(1) = pool(1)
                        case(2)
                            h(1) = 4_int64
                        case default
                            h(1) = int(upper+1, int64)
                    end select
                    call clamp_case(KINDS(kk), h(1:1), [integer ::], [EXTENT, sz], &
                        &trim(NAMES(kk))//', rank 0, size '//char(48+sz))
                end do
                ! ranks 1 to 3: every value of the pool in turn, and indices all inside the range
                do rank = 1, 3
                    n = 2**rank
                    if( rank == 1 ) n = size(pool)
                    h(1:n) = [(pool(1+mod(3*which, size(pool))), which = 1, n)]
                    call clamp_case(KINDS(kk), h(1:n), shape_of(rank, n), [EXTENT, sz], &
                        &trim(NAMES(kk))//', rank '//char(48+rank)//', size '//char(48+sz)//', mixed')
                    h(1:n) = [(int(1+mod(7*which, upper), int64), which = 1, n)]
                    call clamp_case(KINDS(kk), h(1:n), shape_of(rank, n), [EXTENT, sz], &
                        &trim(NAMES(kk))//', rank '//char(48+rank)//', size '//char(48+sz)//', inside')
                end do
            end do
        end do
        ! an int8 index cannot exceed 127: with an extent of 1000 it is only limited from below
        call clamp_case(MLX_DTYPES%int8, [-5_int64, 1_int64, 127_int64], [3], [1000, 1], &
            &'int8 under an extent of 1000')
        ! the recipe written out: mlx_clip to the bounds, and the verdict of the two comparisons
        idx = mlx_from([0, 3, 9, 12, -2])
        call mlx_clamp_indices(idx, 10, clamped, in_range, size=3)
        recipe = mlx_clip(idx, mlx_from(1), mlx_from(8))
        call mlx_to(got(1:5), mlx_astype(clamped, MLX_DTYPES%int64))
        call mlx_to(h(1:5), mlx_astype(recipe, MLX_DTYPES%int64))
        call assert_true(all(got(1:5) == h(1:5)), 'mlx_clamp_indices equals mlx_clip(indices, 1, extent - size + 1)')
        call mlx_item(all(idx >= 1), low_ok)
        call mlx_item(all(idx <= 8), high_ok)
        call mlx_item(in_range, flag)
        call assert_true(logical(flag .eqv. (low_ok .and. high_ok)), 'its verdict equals all(indices >= 1) and all(indices <= extent - size + 1)')
    end subroutine test_clamp_indices

    ! the Fortran shape of a fixture of n elements at rank 1 to 3
    pure function shape_of( rank, n ) result(shp)
        integer, intent(in) :: rank, n
        integer, allocatable :: shp(:)
        select case( rank )
            case(1)
                shp = [n]
            case(2)
                shp = [2, n/2]
            case default
                shp = [2, 2, n/4]
        end select
    end function shape_of

    ! one clamp held to the host: h, of Fortran shape shp (rank 0 when empty), as indices of MLX's kind dtype, with
    ! bounds = (extent, slab size); the host's last start is extent - size + 1, at most the kind's largest value
    subroutine clamp_case( dtype, h, shp, bounds, label )
        integer,          intent(in) :: dtype, bounds(2)
        integer(int64),   intent(in) :: h(:)
        integer,          intent(in) :: shp(:)
        character(len=*), intent(in) :: label
        type(mlx_array)      :: idx, clamped, in_range, wide
        integer(int64)       :: got(size(h)), want(size(h))
        integer              :: kind_got, rank_got, ndim_flag
        integer, allocatable :: shape_got(:)
        logical(c_bool)      :: flag
        logical              :: ok
        integer(int64)       :: upper
        upper = int(bounds(1)-bounds(2)+1, int64)
        if( dtype == MLX_DTYPES%int8 ) upper = min(upper, int(huge(1_int8), int64))
        if( dtype == MLX_DTYPES%int16 ) upper = min(upper, int(huge(1_int16), int64))
        if( dtype == MLX_DTYPES%uint8 ) upper = min(upper, 255_int64)
        if( dtype == MLX_DTYPES%uint16 ) upper = min(upper, 65535_int64)
        idx = mlx_astype(reshape(mlx_from(h), shp), dtype)
        call mlx_clamp_indices(idx, bounds(1), clamped, in_range, size=bounds(2))
        kind_got = clamped%kind()
        rank_got = clamped%ndim()
        shape_got = clamped%shape()
        ndim_flag = in_range%ndim()
        wide = reshape(mlx_astype(clamped, MLX_DTYPES%int64), [product(shp)])
        call mlx_to(got, wide)
        call mlx_item(in_range, flag)
        want = min(max(h, 1_int64), upper)
        ok = kind_got == dtype .and. rank_got == size(shp) .and. ndim_flag == 0
        if( ok ) ok = all(shape_got == shp)
        if( ok ) ok = all(got == want)
        if( ok ) ok = logical(flag) .eqv. all(h == want)
        call assert_true(ok, 'mlx_clamp_indices, '//label//&
            &': the kind, the shape, the host''s clip and its verdict')
    end subroutine clamp_case

    ! the clamp builds a graph and evaluates nothing: the count of operations built since the last evaluation
    ! grows across it and is not reset, and its results are the only live handles it leaves
    subroutine test_clamp_lazy
        type(mlx_array) :: idx, clamped, in_range
        integer(int64)  :: built0, built1
        integer         :: live0
        write(*,'(a)') 'test_clamp_lazy'
        idx = mlx_from([0, 3, 12])
        call mlx_eval(idx)
        live0 = mlx_live_count()
        built0 = mlx_built_since_eval()
        call mlx_clamp_indices(idx, 10, clamped, in_range)
        built1 = mlx_built_since_eval()
        call assert_true(built1 > built0, 'mlx_clamp_indices builds operations and evaluates none: the count since '//&
            &'the last evaluation grows across it')
        call assert_int(live0+2, mlx_live_count(), 'it leaves its two results live and nothing else')
        call clamped%kill()
        call in_range%kill()
        call assert_int(live0, mlx_live_count(), 'released, they leave the live count where it was')
    end subroutine test_clamp_lazy

    ! inside a compiled function, a take of clamped indices far outside the array reads the edge elements, and the
    ! verdict, an output of the function, is false; for indices inside it is true and the take is plain
    subroutine test_clamp_compiled
        type(mlx_function)           :: f, g
        type(mlx_array)              :: xa, ia
        type(mlx_array), allocatable :: outputs(:)
        real(real32)                 :: x(5), t(4)
        logical(c_bool)              :: flag
        integer                      :: st
        write(*,'(a)') 'test_clamp_compiled'
        x = [10._real32, 20._real32, 30._real32, 40._real32, 50._real32]
        xa = mlx_from(x)
        f = mlx_function(clamped_take)
        g = mlx_compile(f)
        ia = mlx_from([-1000000, 3, 1000000, 0])
        call g%apply([xa, ia], outputs, status=st)
        call assert_int(0, st, 'a compiled function that clamps its indices applies')
        if( st /= 0 ) return
        call mlx_to(t, outputs(1))
        call mlx_item(outputs(2), flag)
        call assert_true(all(bits_equal(t, x([1, 3, 5, 1]))), 'a take of clamped indices far outside the array '//&
            &'reads the edge elements, inside a compiled function')
        call assert_true(.not. logical(flag), 'and the verdict, returned as an output, is false')
        ia = mlx_from([5, 1, 2, 4])
        call g%apply([xa, ia], outputs, status=st)
        call assert_int(0, st, 'the compiled function applies to indices inside the array')
        if( st /= 0 ) return
        call mlx_to(t, outputs(1))
        call mlx_item(outputs(2), flag)
        call assert_true(all(bits_equal(t, x([5, 1, 2, 4]))) .and. logical(flag), 'and takes them as they are, with the '//&
            &'verdict true')
    end subroutine test_clamp_compiled

    ! x(k) for indices k clamped to x's extent, and the verdict
    subroutine clamped_take( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array) :: k, ok
        status = 1
        if( size(inputs) /= 2 ) return
        call mlx_clamp_indices(inputs(2), int(inputs(1)%size()), k, ok)
        allocate(outputs(2))
        outputs(1) = mlx_take(inputs(1), k)
        outputs(2) = ok
        status = 0
    end subroutine clamped_take

end module mlxf_ops_index_tester
