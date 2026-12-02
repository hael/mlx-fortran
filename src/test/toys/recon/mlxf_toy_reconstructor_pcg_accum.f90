!@descr: the toy reconstructor_pcg's accumulation of prepared planes on the host backend: SIMPLE's per-particle loop over slabs and its batch walk over ranges, to the same bytes
! SIMPLE's prep_particles, begin_accum, accumulate_batch and accumulate_walk with its walk's helpers, statement for
! statement where the toy has SIMPLE's members: the padded lattice's full-range numerator B and density D take each
! plane's disc through the three-tap window, windows wholly below the fold skipped, those that wrap deposited last.
! The planes arrive prepared (the transfer times the particle and the squared transfer, the half k <= 0 with the
! conjugate mates), each particle's weight applied once. Plain Fortran under OpenMP; no MLX name.
submodule (mlxf_toy_reconstructor_pcg) mlxf_toy_reconstructor_pcg_accum
!$ use omp_lib,     only: omp_get_max_threads, omp_get_num_threads, omp_get_thread_num
use mlxf_test_defs, only: PCG_ACC_CHUNK_BYTES, PCG_KB_FAST_COEFFS
implicit none

! the window's width and the reciprocals SIMPLE's fast polynomial takes (KBWINSZ 1.5: three taps)
real(real32), parameter :: KB_W     = 2._real32 * KBWINSZ
real(real32), parameter :: KB_TWOOW = 2._real32 / KB_W
real(real32), parameter :: KB_ONEOW = 1._real32 / KB_W

! one window's deposit: its first taps, the weights of its taps (three per axis), the values added to B and D
type :: window_deposit
    integer         :: i0(3)      = 0
    real(real32)    :: w(3, 3, 3) = 0._real32
    complex(real32) :: bval       = (0._real32, 0._real32)
    real(real32)    :: dval       = 0._real32
end type window_deposit

! a chunk of the batch walk: its particles ifc .. ifc + nc - 1 and their prepared values on the plane's disc (SIMPLE's
! nc, ifc, wc and ac, in one record)
type :: walk_chunk
    integer                      :: nc  = 0
    integer                      :: ifc = 0
    complex(real32), allocatable :: wc(:,:,:)
    real(real32),    allocatable :: ac(:,:,:)
end type walk_chunk

! a thread's odd-slab windows of one symmetry copy, in row order (SIMPLE's bh, bk and bloc)
type :: walk_bufs
    integer,      allocatable :: bh(:), bk(:)
    real(real32), allocatable :: bloc(:,:)
end type walk_bufs

contains

    module subroutine new_lattice( self )
        class(reconstructor_pcg), intent(inout) :: self
        real(real32) :: rlim
        integer      :: m, i, lo, hi
        m          = self%boxpd
        self%wdim  = 2 * self%iwinsz + 1
        self%lims2 = reshape([-self%Rnat, -self%Rnat, self%Rnat, self%Rnat], [2, 2])
        self%sqlp  = self%Rnat * self%Rnat
        self%lims3 = reshape([-m / 2, -m / 2, -m / 2, m / 2, m / 2 - 1, m / 2 - 1], [3, 2])
        ! the true period's wrap range: the first index's bounds span both Friedel Nyquist mates, the others do not
        self%wlims = self%lims3(2, :)
        rlim        = real(min(self%wlims(2) - self%iwinsz, -self%wlims(1) - self%iwinsz), real32) - 0.5_real32
        self%sq_rim = max(0, int((rlim / real(self%padf, real32))**2) - 1)
        lo = self%wlims(1) - self%iwinsz - 1
        hi = self%wlims(2) + self%iwinsz + 1
        allocate(self%wrap(lo:hi))
        do i = lo, hi
            self%wrap(i) = self%wlims(1) + modulo(i - self%wlims(1), m)
        end do
        self%nsym = 1
        allocate(self%symmats(3, 3, 1), source=0._real32)
        self%symmats(1, 1, 1) = 1._real32
        self%symmats(2, 2, 1) = 1._real32
        self%symmats(3, 3, 1) = 1._real32
    end subroutine new_lattice

    module subroutine prep_particles( self, orientations, weights )
        class(reconstructor_pcg), intent(inout) :: self
        type(ori),                intent(in)    :: orientations(:)
        real(real32), optional,   intent(in)    :: weights(:)
        integer :: i
        if( .not. self%exists )then
            self%msg = 'reconstructor_pcg%prep_particles: refused: no reconstructor (new first)'
            return
        endif
        if( present(weights) )then
            if( size(weights) /= size(orientations) )then
                self%msg = 'reconstructor_pcg%prep_particles: refused: one weight per particle'
                return
            endif
        endif
        if( allocated(self%rotmats) ) deallocate(self%rotmats)
        if( allocated(self%wts) ) deallocate(self%wts)
        self%nptcls = size(orientations)
        allocate(self%rotmats(3, 3, self%nptcls), self%wts(self%nptcls))
        do i = 1, self%nptcls
            self%rotmats(:, :, i) = orientations(i)%rmat
        end do
        self%wts = 1._real32
        if( present(weights) ) self%wts = weights
    end subroutine prep_particles

    module subroutine set_sym( self, pgrpsyms )
        class(reconstructor_pcg), intent(inout) :: self
        type(sym),                intent(in)    :: pgrpsyms
        if( .not. self%exists )then
            self%msg = 'reconstructor_pcg%set_sym: refused: no reconstructor (new first)'
            return
        endif
        if( pgrpsyms%nsym < 1 .or. .not. allocated(pgrpsyms%rmats) )then
            self%msg = 'reconstructor_pcg%set_sym: refused: the point group has no operators'
            return
        endif
        if( size(pgrpsyms%rmats, 3) < pgrpsyms%nsym )then
            self%msg = 'reconstructor_pcg%set_sym: refused: the point group has fewer matrices than operators'
            return
        endif
        self%nsym    = pgrpsyms%nsym
        self%symmats = pgrpsyms%rmats(:, :, 1:pgrpsyms%nsym)
    end subroutine set_sym

    module subroutine begin_accum( self )
        class(reconstructor_pcg), intent(inout) :: self
        integer :: m
        if( .not. self%exists )then
            self%msg = 'reconstructor_pcg%begin_accum: refused: no reconstructor (new first)'
            return
        endif
        if( self%l_mlx )then
            self%msg = 'reconstructor_pcg%begin_accum: refused: the accumulation is the host backend''s; the MLX '// &
                &'backend takes summed accumulators (set_raw_accum)'
            return
        endif
        if( self%nptcls < 1 )then
            self%msg = 'reconstructor_pcg%begin_accum: refused: prep_particles has not been called'
            return
        endif
        if( allocated(self%b_work) ) deallocate(self%b_work)
        if( allocated(self%acc_work) ) deallocate(self%acc_work)
        if( allocated(self%acc%b) ) deallocate(self%acc%b)
        if( allocated(self%acc%d) ) deallocate(self%acc%d)
        allocate(self%acc%b(self%lims3(1, 1):self%lims3(1, 2), self%lims3(2, 1):self%lims3(2, 2), &
            &self%lims3(3, 1):self%lims3(3, 2)), self%acc%d(self%lims3(1, 1):self%lims3(1, 2), &
            &self%lims3(2, 1):self%lims3(2, 2), self%lims3(3, 1):self%lims3(3, 2)))
        ! zeroed by the team, layer by layer, so that no single thread touches every page first
        !$omp parallel do default(shared) private(m) schedule(static) proc_bind(close)
        do m = self%lims3(3, 1), self%lims3(3, 2)
            self%acc%d(:, :, m) = 0._real32
            self%acc%b(:, :, m) = (0._real32, 0._real32)
        end do
        !$omp end parallel do
        self%l_accum   = .true.
        self%l_rhs     = .false.
        self%l_precond = .false.
        self%l_kernel  = .false.
    end subroutine begin_accum

    module subroutine accumulate_batch( self, y_batch, nb, ifrom, nranges, ranges_used, index_used )
        class(reconstructor_pcg), intent(inout) :: self
        type(fplane_type),        intent(in)    :: y_batch(:)
        integer,                  intent(in)    :: nb, ifrom
        integer, optional,        intent(in)    :: nranges
        integer, optional,        intent(out)   :: ranges_used, index_used
        type(raw_accum) :: acc
        integer         :: nr_used, idx_used
        logical         :: l_loop
        nr_used  = 0
        idx_used = 0
        if( present(ranges_used) ) ranges_used = 0
        if( present(index_used) ) index_used = 0
        if( batch_refused(self, 'reconstructor_pcg%accumulate_batch: ', y_batch, nb, ifrom) ) return
        if( nb >= 1 )then
            l_loop = .false.
            if( present(nranges) ) l_loop = nranges == 0
            if( l_loop )then
                ! move_alloc detaches the accumulators from self before they are passed beside it
                call move_alloc(self%acc%b, acc%b)
                call move_alloc(self%acc%d, acc%d)
                call accumulate_rhs_density(self, y_batch(1:nb), ifrom, acc)
                call move_alloc(acc%b, self%acc%b)
                call move_alloc(acc%d, self%acc%d)
            else
                call self%accumulate_walk(y_batch, nb, ifrom, nranges=nranges, nr_used=nr_used, idx_used=idx_used)
            endif
        endif
        if( present(ranges_used) ) ranges_used = nr_used
        if( present(index_used) ) index_used = idx_used
    end subroutine accumulate_batch

    module subroutine accumulate_walk( self, y_batch, nb, ifrom, nranges, idx_force, bounds_force, chunk_max, nr_used, &
        &idx_used )
        class(reconstructor_pcg), intent(inout) :: self
        type(fplane_type),        intent(in)    :: y_batch(:)
        integer,                  intent(in)    :: nb, ifrom
        integer, optional,        intent(in)    :: nranges, idx_force, bounds_force(:), chunk_max
        integer, optional,        intent(out)   :: nr_used, idx_used
        character(len=*), parameter   :: PROC = 'reconstructor_pcg%accumulate_walk: '
        type(raw_accum)               :: acc
        type(walk_chunk)              :: ch
        type(walk_bufs),  allocatable :: bufs(:)
        integer,          allocatable :: bounds(:)
        integer(int64)                :: n2
        integer                       :: nthr, ithr, ncmax, c0, ib, nr, idx, ir, rng(3)
        if( present(nr_used) ) nr_used = 0
        if( present(idx_used) ) idx_used = 0
        if( batch_refused(self, PROC, y_batch, nb, ifrom) ) return
        if( nb < 1 ) return
        if( present(bounds_force) )then
            if( .not. present(idx_force) )then
                self%msg = PROC//'refused: forced ranges need their index'
                return
            endif
            if( idx_force /= 2 .and. idx_force /= 3 )then
                self%msg = PROC//'refused: the range index is the second or the third'
                return
            endif
            if( size(bounds_force) < 2 )then
                self%msg = PROC//'refused: no range'
                return
            endif
            if( bounds_force(1) /= self%wlims(1) .or. bounds_force(size(bounds_force)) /= self%wlims(2) + 1 )then
                self%msg = PROC//'refused: the ranges do not cover the lattice'
                return
            endif
            if( any(bounds_force(2:) <= bounds_force(:size(bounds_force) - 1)) )then
                self%msg = PROC//'refused: a range without a layer'
                return
            endif
        endif
        nthr = 1
        !$ nthr = omp_get_max_threads()
        n2    = int(self%lims2(1, 2) - self%lims2(1, 1) + 1, int64) * int(self%lims2(2, 2) - self%lims2(2, 1) + 1, int64)
        ncmax = int(max(1_int64, PCG_ACC_CHUNK_BYTES / (12_int64 * n2)))
        if( present(chunk_max) ) ncmax = max(1, chunk_max)
        ncmax = min(ncmax, nb)
        nr    = nthr
        if( present(nranges) )then
            if( nranges > 0 ) nr = nranges
        endif
        allocate(ch%wc(self%lims2(1, 1):self%lims2(1, 2), self%lims2(2, 1):self%lims2(2, 2), ncmax), &
            &ch%ac(self%lims2(1, 1):self%lims2(1, 2), self%lims2(2, 1):self%lims2(2, 2), ncmax))
        allocate(bufs(nthr))
        do ithr = 1, nthr
            allocate(bufs(ithr)%bh(n2), bufs(ithr)%bk(n2), bufs(ithr)%bloc(3, n2))
        end do
        ! move_alloc as in accumulate_batch: the accumulators are not passed beside self
        call move_alloc(self%acc%b, acc%b)
        call move_alloc(self%acc%d, acc%d)
        do c0 = 0, nb - 1, ncmax
            ch%nc  = min(ncmax, nb - c0)
            ch%ifc = ifrom + c0
            ! the plane values by prepare_fused_planes itself, its work-sharing loop across each plane, as the
            ! per-particle loop makes them
            !$omp parallel default(shared) private(ib) proc_bind(close)
            do ib = 1, ch%nc
                call prepare_fused_planes(self, ch%ifc + ib - 1, y_batch(c0 + ib), ch%wc(:, :, ib), ch%ac(:, :, ib))
            end do
            !$omp end parallel
            if( present(bounds_force) )then
                idx    = idx_force
                bounds = bounds_force
            else
                call range_layout(self, ch, nr, idx, bounds)
            endif
            if( c0 == 0 )then
                if( present(nr_used) ) nr_used = size(bounds) - 1
                if( present(idx_used) ) idx_used = idx
            endif
            ! one task per range; a thread adds only inside its range, so no two threads write one element
            !$omp parallel do default(shared) private(ir, ithr, rng) schedule(static) proc_bind(close)
            do ir = 1, size(bounds) - 1
                ithr = 1
                !$ ithr = omp_get_thread_num() + 1
                rng = [idx, bounds(ir), bounds(ir + 1) - 1]
                call walk_range(self, ch, rng, bufs(ithr), acc)
            end do
            !$omp end parallel do
        end do
        call move_alloc(acc%b, self%acc%b)
        call move_alloc(acc%d, self%acc%d)
    end subroutine accumulate_walk

    module subroutine get_raw_accum( self, b, d )
        class(reconstructor_pcg),     intent(inout) :: self
        complex(real32), allocatable, intent(out)   :: b(:,:,:)
        real(real32),    allocatable, intent(out)   :: d(:,:,:)
        if( .not. allocated(self%acc%b) )then
            self%msg = 'reconstructor_pcg%get_raw_accum: refused: no accumulators are open (begin_accum)'
            allocate(b(0, 0, 0), d(0, 0, 0))
            return
        endif
        allocate(b(self%lims3(1, 1):self%lims3(1, 2), self%lims3(2, 1):self%lims3(2, 2), &
            &self%lims3(3, 1):self%lims3(3, 2)), d(self%lims3(1, 1):self%lims3(1, 2), &
            &self%lims3(2, 1):self%lims3(2, 2), self%lims3(3, 1):self%lims3(3, 2)))
        b = self%acc%b
        d = self%acc%d
    end subroutine get_raw_accum

    module subroutine fold_open_accum( self )
        class(reconstructor_pcg), intent(inout) :: self
        integer :: h, k, m, pk, pm, n
        n = self%boxpd
        if( allocated(self%b_work) ) deallocate(self%b_work)
        if( allocated(self%acc_work) ) deallocate(self%acc_work)
        allocate(self%b_work(self%box + 1, n, n), self%acc_work(self%box + 1, n, n))
        ! the accumulators of Hermitian planes are read as their h >= 0 half; the redundant Nyquist mate
        ! h = lims3(1, 2) is never written, its value lives where the wrap table sends it
        !$omp parallel do default(shared) private(h, k, m, pk, pm) schedule(static) proc_bind(close)
        do m = self%lims3(3, 1), self%lims3(3, 2)
            pm = 1 + modulo(m, n)
            do k = self%lims3(2, 1), self%lims3(2, 2)
                pk = 1 + modulo(k, n)
                do h = 0, self%lims3(1, 2)
                    self%b_work(h + 1, pk, pm)   = self%acc%b(self%wrap(h), k, m)
                    self%acc_work(h + 1, pk, pm) = self%acc%d(self%wrap(h), k, m)
                end do
            end do
        end do
        !$omp end parallel do
        deallocate(self%acc%b, self%acc%d)
    end subroutine fold_open_accum

    ! ---- the accumulation's private procedures ------------------------------------------------------------------

    ! a batch's refusals, with the caller's name proc: no open accumulators, particles outside prep_particles'
    ! selection, fewer planes than nb, a plane of another box or without its halves
    logical function batch_refused( self, proc, y_batch, nb, ifrom ) result(bad)
        class(reconstructor_pcg), intent(inout) :: self
        character(len=*),         intent(in)    :: proc
        type(fplane_type),        intent(in)    :: y_batch(:)
        integer,                  intent(in)    :: nb, ifrom
        integer :: i, r
        bad = .true.
        if( .not. allocated(self%acc%b) )then
            self%msg = proc//'refused: begin_accum has not been called'
            return
        endif
        if( nb >= 1 )then
            if( ifrom < 1 .or. ifrom + nb - 1 > self%nptcls .or. size(y_batch) < nb )then
                self%msg = proc//'refused: the batch lies outside the particles of prep_particles'
                return
            endif
        endif
        r = self%Rnat
        do i = 1, min(nb, size(y_batch))
            if( y_batch(i)%nyq /= r .or. .not. allocated(y_batch(i)%cmplx_plane) .or. &
                &.not. allocated(y_batch(i)%ctfsq_plane) )then
                self%msg = proc//'refused: a plane of another box'
                return
            endif
            if( lbound(y_batch(i)%cmplx_plane, 1) > -r .or. ubound(y_batch(i)%cmplx_plane, 1) < r .or. &
                &lbound(y_batch(i)%cmplx_plane, 2) > -r .or. ubound(y_batch(i)%cmplx_plane, 2) < 0 .or. &
                &lbound(y_batch(i)%ctfsq_plane, 1) > -r .or. ubound(y_batch(i)%ctfsq_plane, 1) < r .or. &
                &lbound(y_batch(i)%ctfsq_plane, 2) > -r .or. ubound(y_batch(i)%ctfsq_plane, 2) < 0 )then
                self%msg = proc//'refused: a plane of another box'
                return
            endif
        end do
        bad = .false.
    end function batch_refused

    ! SIMPLE's per-particle loop: per particle its values, per symmetry copy the windows of the even slabs, of the
    ! odd slabs (each slab one thread's, so concurrent windows are a slab apart) and, by one thread, those that wrap;
    ! every element receives its windows in this order whatever the team
    subroutine accumulate_rhs_density( self, y_batch, ifrom, acc )
        class(reconstructor_pcg), intent(in)    :: self
        type(fplane_type),        intent(in)    :: y_batch(:)
        integer,                  intent(in)    :: ifrom
        type(raw_accum),          intent(inout) :: acc
        complex(real32),      allocatable :: weighted(:,:)
        real(real32),         allocatable :: absT2(:,:)
        type(window_deposit)              :: dep
        real(real32)                      :: loc(3), rot(3, 3)
        integer                           :: ib, i, g, h, k, nslab, nthr, ithr, iphase, islab, s(2), kr(2)
        if( size(y_batch) < 1 ) return
        allocate(weighted(self%lims2(1, 1):self%lims2(1, 2), self%lims2(2, 1):self%lims2(2, 2)), &
            &absT2(self%lims2(1, 1):self%lims2(1, 2), self%lims2(2, 1):self%lims2(2, 2)))
        nslab = slab_count(self)
        !$omp parallel default(shared) private(ib, i, g, h, k, loc, dep, rot, nthr, ithr, iphase, islab, s, kr) &
        !$omp& proc_bind(close)
        nthr = 1
        ithr = 0
        !$ nthr = omp_get_num_threads()
        !$ ithr = omp_get_thread_num()
        do ib = 1, size(y_batch)
            i = ifrom + ib - 1
            call prepare_fused_planes(self, i, y_batch(ib), weighted, absT2)
            do g = 1, self%nsym
                rot = matmul(self%rotmats(:, :, i), self%symmats(:, :, g))
                do iphase = 0, 1
                    do islab = iphase, nslab - 1, 2
                        ! another thread's slab
                        if( mod(islab / 2, nthr) /= ithr ) cycle
                        s = slab_planes(self, islab)
                        do h = self%lims2(1, 1), self%lims2(1, 2)
                            call slab_k_range(self, h, rot, s, kr)
                            do k = kr(1), kr(2)
                                if( h * h + k * k > self%sqlp ) cycle
                                if( sample_empty(weighted(h, k), absT2(h, k)) ) cycle
                                loc    = plane_loc(self, h, k, rot)
                                dep%i0 = nint(loc) - self%iwinsz
                                ! the exact ownership test
                                if( dep%i0(3) < s(1) .or. dep%i0(3) > s(2) ) cycle
                                if( win_wraps(self, dep%i0) ) cycle
                                ! Hermitian planes: only the h >= 0 half of the accumulators is ever read
                                if( win_below_fold(self, dep%i0) ) cycle
                                dep%w    = kb_window_3d(self, loc)
                                dep%bval = self%padsc * weighted(h, k)
                                dep%dval = absT2(h, k)
                                call scatter_window_pair_nowrap(self, dep, acc)
                            end do
                        end do
                    end do
                    !$omp barrier
                end do
                !$omp single
                do h = self%lims2(1, 1), self%lims2(1, 2)
                    do k = self%lims2(2, 1), self%lims2(2, 2)
                        if( h * h + k * k > self%sqlp ) cycle
                        if( rim_free(self, h, k) ) cycle
                        if( sample_empty(weighted(h, k), absT2(h, k)) ) cycle
                        loc    = plane_loc(self, h, k, rot)
                        dep%i0 = nint(loc) - self%iwinsz
                        if( .not. win_wraps(self, dep%i0) ) cycle
                        if( win_below_fold(self, dep%i0) ) cycle
                        dep%w    = kb_window_3d(self, loc)
                        dep%bval = self%padsc * weighted(h, k)
                        dep%dval = absT2(h, k)
                        call scatter_window_pair(self, dep, acc)
                    end do
                end do
                !$omp end single
            end do
        end do
        !$omp end parallel
    end subroutine accumulate_rhs_density

    ! a chunk's ranges: at most nr of them along the second or the third lattice index, whichever has the lighter
    ! heaviest range (the third on a tie); the estimate is the samples per layer by their window's centre from every
    ! third row and column, a range costing the samples whose window reaches it and a third of its window layers
    subroutine range_layout( self, ch, nr, idx, bounds )
        class(reconstructor_pcg), intent(in)  :: self
        type(walk_chunk),         intent(in)  :: ch
        integer,                  intent(in)  :: nr
        integer,                  intent(out) :: idx
        integer, allocatable,     intent(out) :: bounds(:)
        integer(int64), allocatable :: hist(:,:,:), ph(:), pc(:)
        integer,        allocatable :: first(:), lo_try(:,:)
        integer(int64)              :: blo, bhi, bmid, heavy(2)
        integer                     :: n, nthr, ithr, ib, i, g, h, k, i0(3), a, c, l, ns(2), ireach
        real(real32)                :: loc(3), rot(3, 3)
        n = self%wlims(2) - self%wlims(1) + 1
        if( nr <= 1 )then
            idx    = 3
            bounds = [self%wlims(1), self%wlims(2) + 1]
            return
        endif
        nthr = 1
        !$ nthr = omp_get_max_threads()
        ireach = self%wdim - 1 - self%iwinsz
        allocate(hist(n, 2, nthr), source=0_int64)
        ! balance only, never bytes: the deposited samples by the layer of their window's centre, one column per thread
        !$omp parallel do default(shared) schedule(dynamic, 1) proc_bind(close) private(ib, ithr, i, g, rot, h, k, loc, &
        !$omp& i0, a, c)
        do ib = 1, ch%nc
            ithr = 1
            !$ ithr = omp_get_thread_num() + 1
            i = ch%ifc + ib - 1
            do g = 1, self%nsym
                rot = matmul(self%rotmats(:, :, i), self%symmats(:, :, g))
                do h = self%lims2(1, 1), self%lims2(1, 2), 3
                    do k = self%lims2(2, 1), self%lims2(2, 2), 3
                        if( h * h + k * k > self%sqlp ) cycle
                        if( sample_empty(ch%wc(h, k, ib), ch%ac(h, k, ib)) ) cycle
                        loc = plane_loc(self, h, k, rot)
                        i0  = nint(loc) - self%iwinsz
                        if( win_below_fold(self, i0) ) cycle
                        do a = 2, 3
                            c = min(max(nint(loc(a)) - self%wlims(1) + 1, 1), n)
                            hist(c, a - 1, ithr) = hist(c, a - 1, ithr) + 1_int64
                        end do
                    end do
                end do
            end do
        end do
        !$omp end parallel do
        allocate(ph(0:n), pc(0:n), first(n + 1), lo_try(n + 1, 2))
        do a = 1, 2
            ! prefix sums of the samples by centre (ph) and of the samples whose window covers a layer (pc)
            ph(0) = 0_int64
            do l = 1, n
                ph(l) = ph(l - 1) + sum(hist(l, a, :))
            end do
            pc(0) = 0_int64
            do l = 1, n
                pc(l) = pc(l - 1) + ph(min(n, l + self%iwinsz)) - ph(max(0, l - ireach - 1))
            end do
            ! the heaviest range as light as possible: bisection on the bound and a greedy fill
            blo = 0_int64
            do l = 1, n
                blo = max(blo, cost3(l, l))
            end do
            bhi = max(blo, cost3(1, n))
            do while( blo < bhi )
                bmid = blo + (bhi - blo) / 2_int64
                if( fill(bmid) <= nr )then
                    bhi = bmid
                else
                    blo = bmid + 1_int64
                endif
            end do
            ns(a) = fill(blo)
            lo_try(1:ns(a), a) = first(1:ns(a))
            heavy(a) = blo
        end do
        a = 2
        if( heavy(1) < heavy(2) ) a = 1
        idx = a + 1
        allocate(bounds(ns(a) + 1))
        bounds(1:ns(a))   = self%wlims(1) + lo_try(1:ns(a), a) - 1
        bounds(ns(a) + 1) = self%wlims(2) + 1

    contains

        ! three times the cost of the range of layers p to q (indices 1 to n)
        integer(int64) function cost3( p, q )
            integer, intent(in) :: p, q
            cost3 = 3_int64 * (ph(min(n, q + self%iwinsz)) - ph(max(0, p - ireach - 1))) + (pc(q) - pc(p - 1))
        end function cost3

        ! the ranges a greedy fill under the bound bnd needs, their first layers in first
        integer function fill( bnd )
            integer(int64), intent(in) :: bnd
            integer :: p, q
            fill = 0
            p    = 1
            do while( p <= n )
                q = p
                do while( q < n )
                    if( cost3(p, q + 1) > bnd ) exit
                    q = q + 1
                end do
                fill        = fill + 1
                first(fill) = p
                p           = q + 1
            end do
        end function fill

    end subroutine range_layout

    ! one range rng = [index, lo, hi] along the lattice index (2 or 3): per particle and symmetry copy the windows of
    ! even slabs, of odd slabs (kept in buf) and the wrapping ones, taps inside the range only; an element's windows
    ! of one phase start in one slab, so this is the per-particle loop's order restricted to the range
    subroutine walk_range( self, ch, rng, buf, acc )
        class(reconstructor_pcg), intent(in)    :: self
        type(walk_chunk),         intent(in)    :: ch
        integer,                  intent(in)    :: rng(3)
        type(walk_bufs),          intent(inout) :: buf
        type(raw_accum),          intent(inout) :: acc
        type(window_deposit) :: dep
        real(real32)         :: loc(3), rot(3, 3)
        integer              :: ib, i, g, h, k, kr(2), ilo, ihi, kmax, kb, iseg, nodd, j, idx, lo, hi
        logical              :: l_end
        idx = rng(1)
        lo  = rng(2)
        hi  = rng(3)
        ! a window that wraps along idx reaches only the wdim - 1 layers at either end of it
        l_end = lo <= self%wlims(1) + self%wdim - 2 .or. hi >= self%wlims(2) - self%wdim + 2
        do ib = 1, ch%nc
            i = ch%ifc + ib - 1
            do g = 1, self%nsym
                rot  = matmul(self%rotmats(:, :, i), self%symmats(:, :, g))
                nodd = 0
                do h = self%lims2(1, 1), self%lims2(1, 2)
                    call range_k_interval(self, h, rot, rng, kr)
                    do k = kr(1), kr(2)
                        if( h * h + k * k > self%sqlp ) cycle
                        if( sample_empty(ch%wc(h, k, ib), ch%ac(h, k, ib)) ) cycle
                        loc    = plane_loc(self, h, k, rot)
                        dep%i0 = nint(loc) - self%iwinsz
                        if( win_wraps(self, dep%i0) ) cycle
                        if( dep%i0(idx) > hi .or. dep%i0(idx) + self%wdim - 1 < lo ) cycle
                        if( win_below_fold(self, dep%i0) ) cycle
                        if( mod((dep%i0(3) - self%wlims(1)) / self%wdim, 2) == 1 )then
                            ! an odd slab's window: after every even slab's
                            nodd               = nodd + 1
                            buf%bh(nodd)       = h
                            buf%bk(nodd)       = k
                            buf%bloc(:, nodd)  = loc
                            cycle
                        endif
                        dep%w    = kb_window_3d(self, loc)
                        dep%bval = self%padsc * ch%wc(h, k, ib)
                        dep%dval = ch%ac(h, k, ib)
                        call scatter_window_pair_nowrap_range(self, dep, rng, acc)
                    end do
                end do
                do j = 1, nodd
                    h        = buf%bh(j)
                    k        = buf%bk(j)
                    loc      = buf%bloc(:, j)
                    dep%i0   = nint(loc) - self%iwinsz
                    dep%w    = kb_window_3d(self, loc)
                    dep%bval = self%padsc * ch%wc(h, k, ib)
                    dep%dval = ch%ac(h, k, ib)
                    call scatter_window_pair_nowrap_range(self, dep, rng, acc)
                end do
                ! the wrapping windows last, the rim in row order (two segments per row outside the free middle)
                do h = self%lims2(1, 1), self%lims2(1, 2)
                    if( h * h > self%sqlp ) cycle
                    kmax = int(sqrt(real(self%sqlp - h * h, real32)))
                    kb   = rim_row_start(self, h)
                    ilo  = -kmax
                    ihi  = kmax
                    ! an inner range is reached only by windows that do not wrap along idx: its own k-interval
                    if( .not. l_end )then
                        call range_k_interval(self, h, rot, rng, kr)
                        ilo = kr(1)
                        ihi = kr(2)
                    endif
                    do iseg = 1, 2
                        if( iseg == 1 )then
                            kr(1) = max(-kmax, ilo)
                            kr(2) = min(-kb, ihi)
                        else
                            kr(1) = max(kb, -kb + 1, ilo)
                            kr(2) = min(kmax, ihi)
                        endif
                        do k = kr(1), kr(2)
                            if( h * h + k * k > self%sqlp ) cycle
                            if( rim_free(self, h, k) ) cycle
                            if( sample_empty(ch%wc(h, k, ib), ch%ac(h, k, ib)) ) cycle
                            loc    = plane_loc(self, h, k, rot)
                            dep%i0 = nint(loc) - self%iwinsz
                            if( .not. win_wraps(self, dep%i0) ) cycle
                            if( win_below_fold(self, dep%i0) ) cycle
                            dep%w    = kb_window_3d(self, loc)
                            dep%bval = self%padsc * ch%wc(h, k, ib)
                            dep%dval = ch%ac(h, k, ib)
                            call scatter_window_pair_range(self, dep, rng, acc)
                        end do
                    end do
                end do
            end do
        end do
    end subroutine walk_range

    ! a particle's values on the plane's disc, zero outside it: the prepared plane (k <= 0 as stored, k > 0 the
    ! conjugate mate's) times the particle's weight; a work-sharing loop across the plane inside a parallel region
    subroutine prepare_fused_planes( self, iptcl, y_plane, weighted, absT2 )
        class(reconstructor_pcg), intent(in)  :: self
        integer,                  intent(in)  :: iptcl
        type(fplane_type),        intent(in)  :: y_plane
        complex(real32),          intent(out) :: weighted(self%lims2(1, 1):self%lims2(1, 2), &
                                                         &self%lims2(2, 1):self%lims2(2, 2))
        real(real32), intent(out) :: absT2(self%lims2(1, 1):self%lims2(1, 2), self%lims2(2, 1):self%lims2(2, 2))
        complex(real32) :: c
        real(real32)    :: q
        integer         :: h, k
        !$omp do collapse(2) schedule(static) private(h, k, c, q)
        do k = self%lims2(2, 1), self%lims2(2, 2)
            do h = self%lims2(1, 1), self%lims2(1, 2)
                if( h * h + k * k > self%sqlp )then
                    weighted(h, k) = (0._real32, 0._real32)
                    absT2(h, k)    = 0._real32
                    cycle
                endif
                if( k <= 0 )then
                    c = y_plane%cmplx_plane(h, k)
                    q = y_plane%ctfsq_plane(h, k)
                else
                    c = conjg(y_plane%cmplx_plane(-h, -k))
                    q = y_plane%ctfsq_plane(-h, -k)
                endif
                weighted(h, k) = self%wts(iptcl) * c
                absT2(h, k)    = self%wts(iptcl) * q
            end do
        end do
        !$omp end do
    end subroutine prepare_fused_planes

    ! a sample with nothing to deposit: both values zero
    pure logical function sample_empty( c, q )
        complex(real32), intent(in) :: c
        real(real32),    intent(in) :: q
        sample_empty = .not. (abs(q) > 0._real32 .or. abs(real(c)) > 0._real32 .or. abs(aimag(c)) > 0._real32)
    end function sample_empty

    ! the padded lattice's location of plane point (h, k) under the rotation rot: padf [h, k, 0] rot
    pure function plane_loc( self, h, k, rot ) result(loc)
        class(reconstructor_pcg), intent(in) :: self
        integer,                  intent(in) :: h, k
        real(real32),             intent(in) :: rot(3, 3)
        real(real32) :: loc(3)
        loc = real(self%padf, real32) * matmul(real([h, k, 0], real32), rot)
    end function plane_loc

    ! whether the window of plane point (h, k) provably cannot wrap: |loc| = padf |(h, k)| for every rotation
    pure logical function rim_free( self, h, k )
        class(reconstructor_pcg), intent(in) :: self
        integer,                  intent(in) :: h, k
        rim_free = h * h + k * k <= self%sq_rim
    end function rim_free

    ! the first k >= 0 of row h that rim_free does not exempt: |k| < kb is free
    pure integer function rim_row_start( self, h ) result(kb)
        class(reconstructor_pcg), intent(in) :: self
        integer,                  intent(in) :: h
        kb = isqrt(self%sq_rim - h * h)
        do while( kb >= 0 )
            if( rim_free(self, h, kb) ) exit
            kb = kb - 1
        end do
        kb = kb + 1
    end function rim_row_start

    ! floor(sqrt(n)), -1 for n < 0
    pure integer function isqrt( n ) result(r)
        integer, intent(in) :: n
        if( n < 0 )then
            r = -1
            return
        endif
        r = int(sqrt(real(n, real32)))
        do while( (r + 1) * (r + 1) <= n )
            r = r + 1
        end do
        do while( r * r > n )
            r = r - 1
        end do
    end function isqrt

    ! whether the window straddles the period's wrap boundary on any index
    pure logical function win_wraps( self, i0 )
        class(reconstructor_pcg), intent(in) :: self
        integer,                  intent(in) :: i0(3)
        win_wraps = any(i0 < self%wlims(1)) .or. any(i0 + self%wdim - 1 > self%wlims(2))
    end function win_wraps

    ! whether the window lies wholly in the h < 0 half, clear of the wrapped Nyquist mate at wlims(1): the
    ! accumulators are read as their h >= 0 half, and the plane point's Friedel mate deposits the mirrored window
    pure logical function win_below_fold( self, i0 )
        class(reconstructor_pcg), intent(in) :: self
        integer,                  intent(in) :: i0(3)
        win_below_fold = i0(1) + self%wdim - 1 < 0 .and. i0(1) > self%wlims(1)
    end function win_below_fold

    ! the slabs of the period, wdim layers each along the third index (the last may be thinner)
    pure integer function slab_count( self )
        class(reconstructor_pcg), intent(in) :: self
        slab_count = (self%wlims(2) - self%wlims(1) + self%wdim) / self%wdim
    end function slab_count

    ! the layers s a window's first layer i0(3) lies in to belong to slab islab (0-based)
    pure function slab_planes( self, islab ) result(s)
        class(reconstructor_pcg), intent(in) :: self
        integer,                  intent(in) :: islab
        integer :: s(2)
        s(1) = self%wlims(1) + islab * self%wdim
        s(2) = min(s(1) + self%wdim - 1, self%wlims(2))
    end function slab_planes

    ! the k-interval kr of row h holding every window that starts in the layers s(1) .. s(2) of the third index; a
    ! superset (row_k_interval), the caller applies the exact test
    pure subroutine slab_k_range( self, h, rot, s, kr )
        class(reconstructor_pcg), intent(in)  :: self
        integer,                  intent(in)  :: h, s(2)
        real(real32),             intent(in)  :: rot(3, 3)
        integer,                  intent(out) :: kr(2)
        call row_k_interval(self, h, rot(1:2, 3), [real(s(1) + self%iwinsz, real32) - 0.5_real32, &
            &real(s(2) + self%iwinsz, real32) + 0.5_real32], kr)
    end subroutine slab_k_range

    ! the k-interval kr of row h holding every window that reaches the layers rng(2) .. rng(3) along the index rng(1):
    ! nint(loc(idx)) - iwinsz in [lo - wdim + 1, hi]; a superset (row_k_interval)
    pure subroutine range_k_interval( self, h, rot, rng, kr )
        class(reconstructor_pcg), intent(in)  :: self
        integer,                  intent(in)  :: h, rng(3)
        real(real32),             intent(in)  :: rot(3, 3)
        integer,                  intent(out) :: kr(2)
        call row_k_interval(self, h, rot(1:2, rng(1)), [real(rng(2) - self%wdim + 1 + self%iwinsz, real32) - &
            &0.5_real32, real(rng(3) + self%iwinsz, real32) + 0.5_real32], kr)
    end subroutine range_k_interval

    ! the k-interval kr of row h holding every sample whose coordinate a + b k along an index (rc = that column's first
    ! two rows) lies in f(1) .. f(2), clipped to the disc: widened by the coordinate's rounding in k-steps, the whole
    ! row when the slope is lost in it; kr(1) > kr(2) when the row misses
    pure subroutine row_k_interval( self, h, rc, f, kr )
        class(reconstructor_pcg), intent(in)  :: self
        integer,                  intent(in)  :: h
        real(real32),             intent(in)  :: rc(2), f(2)
        integer,                  intent(out) :: kr(2)
        real(real32) :: a, b, t1, t2, tmax, tol
        integer      :: kmax, m
        kr = [1, 0]
        if( h * h > self%sqlp ) return
        kmax = int(sqrt(real(self%sqlp - h * h, real32)))
        a    = real(self%padf, real32) * real(h, real32) * rc(1)
        b    = real(self%padf, real32) * rc(2)
        ! a few spacings of the largest |loc| (unit-norm columns)
        tol  = 4._real32 * spacing(real(self%padf * self%Rnat, real32))
        if( a + abs(b) * real(kmax, real32) + tol < f(1) - 0.5_real32 .or. &
            &a - abs(b) * real(kmax, real32) - tol > f(2) + 0.5_real32 ) return
        if( abs(b) * real(2 * kmax + 2, real32) <= tol )then
            ! zero for an axis-aligned plane
            kr = [-kmax, kmax]
            return
        endif
        tmax  = real(kmax, real32) + 2._real32
        t1    = max(-tmax, min(tmax, (f(1) - a) / b))
        t2    = max(-tmax, min(tmax, (f(2) - a) / b))
        m     = 1 + ceiling(tol / abs(b))
        kr(1) = max(-kmax, floor(min(t1, t2)) - m)
        kr(2) = min(kmax, ceiling(max(t1, t2)) + m)
    end subroutine row_k_interval

    ! SIMPLE's window weights of the three taps per axis at nint(loc) - iwinsz .., each axis normalised by the
    ! reciprocal of its sum: w(i, j, k) = wx(i) (wy(j) wz(k))
    pure function kb_window_3d( self, loc ) result(w)
        class(reconstructor_pcg), intent(in) :: self
        real(real32),             intent(in) :: loc(3)
        real(real32) :: w(3, 3, 3), base(3), ww(3), wx(3), wy(3), wz(3)
        integer      :: i, j
        base = real(nint(loc) - self%iwinsz, real32) - loc
        do i = 1, 3
            ww    = apod_fast(base + real(i - 1, real32))
            wx(i) = ww(1)
            wy(i) = ww(2)
            wz(i) = ww(3)
        end do
        wx = wx * (1._real32 / sum(wx))
        wy = wy * (1._real32 / sum(wy))
        wz = wz * (1._real32 / sum(wz))
        do j = 1, 3
            do i = 1, 3
                w(:, i, j) = wx(:) * (wy(i) * wz(j))
            end do
        end do
    end function kb_window_3d

    ! SIMPLE's fast window: its polynomial in u = 1 - (2 x / W)**2 by Horner, over W, zero beyond W / 2
    elemental real(real32) function apod_fast( x ) result(r)
        real(real32), intent(in) :: x
        real(real32) :: p, q, u
        integer      :: i
        if( abs(x) > KBWINSZ )then
            r = 0._real32
            return
        endif
        q = KB_TWOOW * x
        u = max(0._real32, 1._real32 - q * q)
        p = PCG_KB_FAST_COEFFS(14)
        do i = 13, 0, -1
            p = p * u + PCG_KB_FAST_COEFFS(i)
        end do
        r = KB_ONEOW * p
    end function apod_fast

    ! B and D through one window, every tap wrapped into the period
    pure subroutine scatter_window_pair( self, dep, acc )
        class(reconstructor_pcg), intent(in)    :: self
        type(window_deposit),     intent(in)    :: dep
        type(raw_accum),          intent(inout) :: acc
        integer :: di, dj, dk, hh, kk, mm
        do dk = 1, self%wdim
            mm = self%wrap(dep%i0(3) + dk - 1)
            do dj = 1, self%wdim
                kk = self%wrap(dep%i0(2) + dj - 1)
                do di = 1, self%wdim
                    hh = self%wrap(dep%i0(1) + di - 1)
                    acc%b(hh, kk, mm) = acc%b(hh, kk, mm) + dep%w(di, dj, dk) * dep%bval
                    acc%d(hh, kk, mm) = acc%d(hh, kk, mm) + dep%w(di, dj, dk) * dep%dval
                end do
            end do
        end do
    end subroutine scatter_window_pair

    ! B and D through one window that does not wrap, indexed directly
    pure subroutine scatter_window_pair_nowrap( self, dep, acc )
        class(reconstructor_pcg), intent(in)    :: self
        type(window_deposit),     intent(in)    :: dep
        type(raw_accum),          intent(inout) :: acc
        integer :: di, dj, dk, h0, kk, mm
        h0 = dep%i0(1)
        do dk = 1, self%wdim
            mm = dep%i0(3) + dk - 1
            do dj = 1, self%wdim
                kk = dep%i0(2) + dj - 1
                do di = 1, self%wdim
                    acc%b(h0 + di - 1, kk, mm) = acc%b(h0 + di - 1, kk, mm) + dep%w(di, dj, dk) * dep%bval
                    acc%d(h0 + di - 1, kk, mm) = acc%d(h0 + di - 1, kk, mm) + dep%w(di, dj, dk) * dep%dval
                end do
            end do
        end do
    end subroutine scatter_window_pair_nowrap

    ! scatter_window_pair restricted to the taps whose wrapped layer along the index rng(1) lies in rng(2) .. rng(3)
    pure subroutine scatter_window_pair_range( self, dep, rng, acc )
        class(reconstructor_pcg), intent(in)    :: self
        type(window_deposit),     intent(in)    :: dep
        integer,                  intent(in)    :: rng(3)
        type(raw_accum),          intent(inout) :: acc
        integer :: di, dj, dk, hh, kk, mm
        do dk = 1, self%wdim
            mm = self%wrap(dep%i0(3) + dk - 1)
            if( rng(1) == 3 )then
                if( mm < rng(2) .or. mm > rng(3) ) cycle
            endif
            do dj = 1, self%wdim
                kk = self%wrap(dep%i0(2) + dj - 1)
                if( rng(1) == 2 )then
                    if( kk < rng(2) .or. kk > rng(3) ) cycle
                endif
                do di = 1, self%wdim
                    hh = self%wrap(dep%i0(1) + di - 1)
                    acc%b(hh, kk, mm) = acc%b(hh, kk, mm) + dep%w(di, dj, dk) * dep%bval
                    acc%d(hh, kk, mm) = acc%d(hh, kk, mm) + dep%w(di, dj, dk) * dep%dval
                end do
            end do
        end do
    end subroutine scatter_window_pair_range

    ! scatter_window_pair_nowrap restricted to the taps whose layer along the index rng(1) lies in rng(2) .. rng(3)
    pure subroutine scatter_window_pair_nowrap_range( self, dep, rng, acc )
        class(reconstructor_pcg), intent(in)    :: self
        type(window_deposit),     intent(in)    :: dep
        integer,                  intent(in)    :: rng(3)
        type(raw_accum),          intent(inout) :: acc
        integer :: di, dj, dk, h0, kk, mm, dj_lo, dj_hi, dk_lo, dk_hi
        h0    = dep%i0(1)
        dj_lo = 1
        dj_hi = self%wdim
        dk_lo = 1
        dk_hi = self%wdim
        if( rng(1) == 3 )then
            dk_lo = max(1, rng(2) - dep%i0(3) + 1)
            dk_hi = min(self%wdim, rng(3) - dep%i0(3) + 1)
        else
            dj_lo = max(1, rng(2) - dep%i0(2) + 1)
            dj_hi = min(self%wdim, rng(3) - dep%i0(2) + 1)
        endif
        do dk = dk_lo, dk_hi
            mm = dep%i0(3) + dk - 1
            do dj = dj_lo, dj_hi
                kk = dep%i0(2) + dj - 1
                do di = 1, self%wdim
                    acc%b(h0 + di - 1, kk, mm) = acc%b(h0 + di - 1, kk, mm) + dep%w(di, dj, dk) * dep%bval
                    acc%d(h0 + di - 1, kk, mm) = acc%d(h0 + di - 1, kk, mm) + dep%w(di, dj, dk) * dep%dval
                end do
            end do
        end do
    end subroutine scatter_window_pair_nowrap_range

end submodule mlxf_toy_reconstructor_pcg_accum
