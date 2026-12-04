!@descr: the toy reconstructor's accumulation of prepared planes on the host backend: SIMPLE's batch walk over ranges into half accumulators, one sweep per particle and symmetry copy
! SIMPLE's prep_particles, begin_accum, accumulate_batch and accumulate_walk with the walk's helpers, statement for
! statement where the toy has SIMPLE's members: the half accumulators B and D (rows hlims, a wrapped tap's row
! through hrow) take each plane's disc through the three-tap window, rows ascending in h and samples in k, a window
! wholly below the fold skipped and a wrapping one deposited in its place. The planes arrive prepared (the transfer
! times the particle and the squared transfer, the half k <= 0 with the conjugate mates), each particle's weight
! applied once. Plain Fortran under OpenMP; no MLX name.
submodule (mlxf_toy_reconstructor) mlxf_toy_reconstructor_accum
!$ use omp_lib,     only: omp_get_max_threads, omp_get_thread_num
use mlxf_test_defs, only: PCG_ACC_CHUNK_BYTES, PCG_KB_FAST_COEFFS
implicit none

! the window's width and the reciprocals SIMPLE's fast polynomial takes (KBWINSZ 1.5: three taps)
real(real32), parameter :: KB_W     = 2._real32 * KBWINSZ
real(real32), parameter :: KB_TWOOW = 2._real32 / KB_W
real(real32), parameter :: KB_ONEOW = 1._real32 / KB_W

! one window's deposit: its first taps, the window's separable factors (three taps per axis, a tap's weight
! wx(i) (wy(j) wz(k))), the values added to B and D
type :: window_deposit
    integer         :: i0(3) = 0
    real(real32)    :: wx(3) = 0._real32
    real(real32)    :: wy(3) = 0._real32
    real(real32)    :: wz(3) = 0._real32
    complex(real32) :: bval  = (0._real32, 0._real32)
    real(real32)    :: dval  = 0._real32
end type window_deposit

! a chunk of the batch walk: its particles ifc .. ifc + nc - 1 and their records pv(3, k, h, ib) on the plane's disc,
! k fastest (the weighted value's real and imaginary parts, the weighted squared transfer; SIMPLE's nc, ifc and pv
! in one record)
type :: walk_chunk
    integer                   :: nc  = 0
    integer                   :: ifc = 0
    real(real32), allocatable :: pv(:,:,:,:)
end type walk_chunk

contains

    module subroutine new_lattice( self )
        class(reconstructor), intent(inout) :: self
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
        ! the half accumulators keep the rows their readers take (h = 0 to lims3(1, 2) - 1, and the wrapped Nyquist
        ! mate at lims3(1, 2)), the rows a deposited window reaches below h = 0 and a sink row for taps nothing reads
        self%hlims = [-(self%wdim - 1), self%lims3(1, 2) + 1]
        allocate(self%hrow(lo:hi))
        do i = lo, hi
            if( self%wrap(i) == self%wlims(1) )then
                self%hrow(i) = self%lims3(1, 2)
            else if( self%wrap(i) >= self%hlims(1) )then
                self%hrow(i) = self%wrap(i)
            else
                self%hrow(i) = self%hlims(2)
            endif
        end do
        self%nsym = 1
        allocate(self%symmats(3, 3, 1), source=0._real32)
        self%symmats(1, 1, 1) = 1._real32
        self%symmats(2, 2, 1) = 1._real32
        self%symmats(3, 3, 1) = 1._real32
    end subroutine new_lattice

    module subroutine prep_particles( self, orientations, weights )
        class(reconstructor), intent(inout)        :: self
        type(ori),            intent(in)           :: orientations(:)
        real(real32),         optional, intent(in) :: weights(:)
        integer :: i
        if( .not. self%exists )then
            self%msg = 'reconstructor%prep_particles: refused: no reconstructor (new first)'
            return
        endif
        if( present(weights) )then
            if( size(weights) /= size(orientations) )then
                self%msg = 'reconstructor%prep_particles: refused: one weight per particle'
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
        class(reconstructor), intent(inout) :: self
        type(sym),            intent(in)    :: pgrpsyms
        if( .not. self%exists )then
            self%msg = 'reconstructor%set_sym: refused: no reconstructor (new first)'
            return
        endif
        if( pgrpsyms%nsym < 1 .or. .not. allocated(pgrpsyms%rmats) )then
            self%msg = 'reconstructor%set_sym: refused: the point group has no operators'
            return
        endif
        if( size(pgrpsyms%rmats, 3) < pgrpsyms%nsym )then
            self%msg = 'reconstructor%set_sym: refused: the point group has fewer matrices than operators'
            return
        endif
        self%nsym    = pgrpsyms%nsym
        self%symmats = pgrpsyms%rmats(:, :, 1:pgrpsyms%nsym)
    end subroutine set_sym

    module subroutine begin_accum( self )
        class(reconstructor), intent(inout) :: self
        integer :: m
        if( .not. self%exists )then
            self%msg = 'reconstructor%begin_accum: refused: no reconstructor (new first)'
            return
        endif
        if( self%l_mlx )then
            self%msg = 'reconstructor%begin_accum: refused: the accumulation is the host backend''s; the MLX '// &
                &'backend takes summed accumulators (set_raw_accum)'
            return
        endif
        if( self%nptcls < 1 )then
            self%msg = 'reconstructor%begin_accum: refused: prep_particles has not been called'
            return
        endif
        if( allocated(self%b_work) ) deallocate(self%b_work)
        if( allocated(self%acc_work) ) deallocate(self%acc_work)
        if( allocated(self%acc%b) ) deallocate(self%acc%b)
        if( allocated(self%acc%d) ) deallocate(self%acc%d)
        allocate(self%acc%b(self%hlims(1):self%hlims(2), self%lims3(2, 1):self%lims3(2, 2), &
            &self%lims3(3, 1):self%lims3(3, 2)), self%acc%d(self%hlims(1):self%hlims(2), &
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

    module subroutine accumulate_batch( self, y_batch, nb, ifrom, ranges_used, index_used )
        class(reconstructor), intent(inout)         :: self
        type(fplane_type),    intent(in)            :: y_batch(:)
        integer,              intent(in)            :: nb, ifrom
        integer,              optional, intent(out) :: ranges_used, index_used
        integer :: nr_used, idx_used
        nr_used  = 0
        idx_used = 0
        if( present(ranges_used) ) ranges_used = 0
        if( present(index_used) ) index_used = 0
        if( batch_refused(self, 'reconstructor%accumulate_batch: ', y_batch, nb, ifrom) ) return
        if( nb >= 1 ) call self%accumulate_walk(y_batch, nb, ifrom, nr_used=nr_used, idx_used=idx_used)
        if( present(ranges_used) ) ranges_used = nr_used
        if( present(index_used) ) index_used = idx_used
    end subroutine accumulate_batch

    module subroutine accumulate_walk( self, y_batch, nb, ifrom, nranges, idx_force, bounds_force, chunk_max, nr_used, &
        &idx_used )
        class(reconstructor), intent(inout)         :: self
        type(fplane_type),    intent(in)            :: y_batch(:)
        integer,              intent(in)            :: nb, ifrom
        integer,              optional, intent(in)  :: nranges, idx_force, bounds_force(:), chunk_max
        integer,              optional, intent(out) :: nr_used, idx_used
        character(len=*), parameter :: PROC = 'reconstructor%accumulate_walk: '
        type(raw_accum)             :: acc
        type(walk_chunk)            :: ch
        integer,        allocatable :: bounds(:)
        integer(int64)              :: n2
        integer                     :: nthr, ncmax, c0, nr, idx, ir, rng(3)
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
        ! a sample's record with k fastest, as the walk reads it
        allocate(ch%pv(3, self%lims2(2, 1):self%lims2(2, 2), self%lims2(1, 1):self%lims2(1, 2), ncmax))
        ! move_alloc detaches the accumulators from self before they are passed beside it
        call move_alloc(self%acc%b, acc%b)
        call move_alloc(self%acc%d, acc%d)
        do c0 = 0, nb - 1, ncmax
            ch%nc  = min(ncmax, nb - c0)
            ch%ifc = ifrom + c0
            call prepare_chunk(self, y_batch(c0 + 1:c0 + ch%nc), ch)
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
            !$omp parallel do default(shared) private(ir, rng) schedule(static) proc_bind(close)
            do ir = 1, size(bounds) - 1
                rng = [idx, bounds(ir), bounds(ir + 1) - 1]
                call walk_range(self, ch, rng, acc)
            end do
            !$omp end parallel do
        end do
        call move_alloc(acc%b, self%acc%b)
        call move_alloc(acc%d, self%acc%d)
    end subroutine accumulate_walk

    module subroutine get_raw_accum( self, b, d )
        class(reconstructor), intent(inout)            :: self
        complex(real32),      allocatable, intent(out) :: b(:,:,:)
        real(real32),         allocatable, intent(out) :: d(:,:,:)
        integer :: hm
        if( .not. allocated(self%acc%b) )then
            self%msg = 'reconstructor%get_raw_accum: refused: no accumulators are open (begin_accum)'
            allocate(b(0, 0, 0), d(0, 0, 0))
            return
        endif
        hm = self%lims3(1, 2)
        allocate(b(self%lims3(1, 1):self%lims3(1, 2), self%lims3(2, 1):self%lims3(2, 2), &
            &self%lims3(3, 1):self%lims3(3, 2)), source=(0._real32, 0._real32))
        allocate(d(self%lims3(1, 1):self%lims3(1, 2), self%lims3(2, 1):self%lims3(2, 2), &
            &self%lims3(3, 1):self%lims3(3, 2)), source=0._real32)
        b(self%hlims(1):hm - 1, :, :) = self%acc%b(self%hlims(1):hm - 1, :, :)
        d(self%hlims(1):hm - 1, :, :) = self%acc%d(self%hlims(1):hm - 1, :, :)
        b(self%lims3(1, 1), :, :)     = self%acc%b(hm, :, :)
        d(self%lims3(1, 1), :, :)     = self%acc%d(hm, :, :)
    end subroutine get_raw_accum

    module subroutine fold_open_accum( self )
        class(reconstructor), intent(inout) :: self
        integer :: h, k, m, pk, pm, n
        n = self%boxpd
        if( allocated(self%b_work) ) deallocate(self%b_work)
        if( allocated(self%acc_work) ) deallocate(self%acc_work)
        allocate(self%b_work(self%box + 1, n, n), self%acc_work(self%box + 1, n, n))
        ! the rows h = 0 .. lims3(1, 2) as they are, the last the wrapped Nyquist mate (fold_half_accum's read)
        !$omp parallel do default(shared) private(h, k, m, pk, pm) schedule(static) proc_bind(close)
        do m = self%lims3(3, 1), self%lims3(3, 2)
            pm = 1 + modulo(m, n)
            do k = self%lims3(2, 1), self%lims3(2, 2)
                pk = 1 + modulo(k, n)
                do h = 0, self%lims3(1, 2)
                    self%b_work(h + 1, pk, pm)   = self%acc%b(h, k, m)
                    self%acc_work(h + 1, pk, pm) = self%acc%d(h, k, m)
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
        class(reconstructor), intent(inout) :: self
        character(len=*),     intent(in)    :: proc
        type(fplane_type),    intent(in)    :: y_batch(:)
        integer,              intent(in)    :: nb, ifrom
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

    ! the records of the chunk's particles from the prepared planes y, one plane per task: no meeting inside a plane
    subroutine prepare_chunk( self, y, ch )
        class(reconstructor), intent(in)    :: self
        type(fplane_type),    intent(in)    :: y(:)
        type(walk_chunk),     intent(inout) :: ch
        integer :: ib
        !$omp parallel do default(shared) private(ib) schedule(dynamic, 1) proc_bind(close)
        do ib = 1, ch%nc
            call plane_values(self, ch%ifc + ib - 1, y(ib), ch%pv(:, :, :, ib))
        end do
        !$omp end parallel do
    end subroutine prepare_chunk

    ! a particle's records on the plane's disc, zero outside it: the prepared plane (k <= 0 as stored, k > 0 the
    ! conjugate mate's) times the particle's weight, the value's real and imaginary parts and the squared transfer
    subroutine plane_values( self, iptcl, y_plane, pv )
        class(reconstructor), intent(in) :: self
        integer,              intent(in) :: iptcl
        type(fplane_type),    intent(in) :: y_plane
        real(real32),             intent(out) :: pv(3, self%lims2(2, 1):self%lims2(2, 2), &
                                                       &self%lims2(1, 1):self%lims2(1, 2))
        complex(real32) :: c, wv
        real(real32)    :: q
        integer         :: h, k
        do h = self%lims2(1, 1), self%lims2(1, 2)
            do k = self%lims2(2, 1), self%lims2(2, 2)
                if( h * h + k * k > self%sqlp )then
                    pv(:, k, h) = 0._real32
                    cycle
                endif
                if( k <= 0 )then
                    c = y_plane%cmplx_plane(h, k)
                    q = y_plane%ctfsq_plane(h, k)
                else
                    c = conjg(y_plane%cmplx_plane(-h, -k))
                    q = y_plane%ctfsq_plane(-h, -k)
                endif
                wv          = self%wts(iptcl) * c
                pv(1, k, h) = real(wv)
                pv(2, k, h) = aimag(wv)
                pv(3, k, h) = self%wts(iptcl) * q
            end do
        end do
    end subroutine plane_values

    ! a chunk's ranges: at most nr of them along the second or the third lattice index, whichever has the lighter
    ! heaviest range (the third on a tie); the estimate is the samples per layer by their window's centre from every
    ! third row and column, a range costing the samples whose window reaches it and a third of its window layers
    subroutine range_layout( self, ch, nr, idx, bounds )
        class(reconstructor), intent(in)               :: self
        type(walk_chunk),     intent(in)               :: ch
        integer,              intent(in)               :: nr
        integer,              intent(out)              :: idx
        integer,              allocatable, intent(out) :: bounds(:)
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
                        if( pv_empty(ch%pv(:, k, h, ib)) ) cycle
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

    ! one range rng = [index, lo, hi] along the lattice index (2 or 3), taps inside it only: per particle and symmetry
    ! copy one sweep, rows ascending in h and samples ascending in k, a wrapping window in its place, so an element
    ! receives its additions in that order whatever the ranges. An end range also visits the rows' rim, whose windows
    ! may wrap along the index, each sample once in ascending k
    subroutine walk_range( self, ch, rng, acc )
        class(reconstructor), intent(in)    :: self
        type(walk_chunk),     intent(in)    :: ch
        integer,              intent(in)    :: rng(3)
        type(raw_accum),      intent(inout) :: acc
        type(window_deposit) :: dep
        real(real32)         :: loc(3), rot(3, 3)
        integer              :: ib, i, g, h, k, kmax, kb, seg(2, 3), order(3), nseg, iseg, jseg, knext, d, j, idx, lo, hi
        logical              :: l_end, l_wrap, l_reach
        idx = rng(1)
        lo  = rng(2)
        hi  = rng(3)
        ! a window that wraps along idx reaches only the wdim - 1 layers at either end of it
        l_end = lo <= self%wlims(1) + self%wdim - 2 .or. hi >= self%wlims(2) - self%wdim + 2
        do ib = 1, ch%nc
            i = ch%ifc + ib - 1
            do g = 1, self%nsym
                rot = matmul(self%rotmats(:, :, i), self%symmats(:, :, g))
                do h = self%lims2(1, 1), self%lims2(1, 2)
                    if( h * h > self%sqlp ) cycle
                    ! the row's samples whose windows reach the range without wrapping along idx, and an end range's rim
                    ! (rim_row_start: |k| < kb cannot wrap), visited once each in ascending k
                    call range_k_interval(self, h, rot, rng, seg(:, 1))
                    nseg  = 1
                    order = [1, 2, 3]
                    if( l_end )then
                        kmax      = int(sqrt(real(self%sqlp - h * h, real32)))
                        kb        = rim_row_start(self, h)
                        seg(:, 2) = [-kmax, -kb]
                        seg(:, 3) = [max(kb, -kb + 1), kmax]
                        nseg      = 3
                        order     = [2, 1, 3]
                        if( seg(1, 1) > seg(1, 3) ) order = [2, 3, 1]
                    endif
                    knext = self%lims2(2, 1)
                    do iseg = 1, nseg
                        jseg = order(iseg)
                        if( seg(1, jseg) > seg(2, jseg) ) cycle
                        do k = max(seg(1, jseg), knext), seg(2, jseg)
                            if( h * h + k * k > self%sqlp ) cycle
                            if( pv_empty(ch%pv(:, k, h, ib)) ) cycle
                            loc    = plane_loc(self, h, k, rot)
                            dep%i0 = nint(loc) - self%iwinsz
                            if( win_below_fold(self, dep%i0) ) cycle
                            l_wrap = win_wraps(self, dep%i0)
                            if( l_wrap )then
                                l_reach = .false.
                                do d = 0, self%wdim - 1
                                    j = self%wrap(dep%i0(idx) + d)
                                    if( j >= lo .and. j <= hi ) l_reach = .true.
                                end do
                                if( .not. l_reach ) cycle
                            else
                                if( dep%i0(idx) > hi .or. dep%i0(idx) + self%wdim - 1 < lo ) cycle
                            endif
                            call apod_vecs_3d_fast(self, loc, dep)
                            dep%bval = self%padsc * cmplx(ch%pv(1, k, h, ib), ch%pv(2, k, h, ib), kind=real32)
                            dep%dval = ch%pv(3, k, h, ib)
                            if( l_wrap .or. dep%i0(1) <= self%wlims(1) )then
                                ! through hrow: wrapping taps, and a window at the lowest h reaching the mate and the sink
                                call scatter_window_pair_range(self, dep, rng, acc)
                            else
                                call scatter_window_pair_nowrap_range(self, dep, rng, acc)
                            endif
                        end do
                        knext = max(knext, seg(2, jseg) + 1)
                    end do
                end do
            end do
        end do
    end subroutine walk_range

    ! a sample with nothing to deposit: its record all zero
    pure logical function pv_empty( p )
        real(real32), intent(in) :: p(3)
        pv_empty = .not. (abs(p(3)) > 0._real32 .or. abs(p(1)) > 0._real32 .or. abs(p(2)) > 0._real32)
    end function pv_empty

    ! the padded lattice's location of plane point (h, k) under the rotation rot: padf [h, k, 0] rot
    pure function plane_loc( self, h, k, rot ) result(loc)
        class(reconstructor), intent(in) :: self
        integer,              intent(in) :: h, k
        real(real32),         intent(in) :: rot(3, 3)
        real(real32) :: loc(3)
        loc = real(self%padf, real32) * matmul(real([h, k, 0], real32), rot)
    end function plane_loc

    ! whether the window of plane point (h, k) provably cannot wrap: |loc| = padf |(h, k)| for every rotation
    pure logical function rim_free( self, h, k )
        class(reconstructor), intent(in) :: self
        integer,              intent(in) :: h, k
        rim_free = h * h + k * k <= self%sq_rim
    end function rim_free

    ! the first k >= 0 of row h that rim_free does not exempt: |k| < kb is free
    pure integer function rim_row_start( self, h ) result(kb)
        class(reconstructor), intent(in) :: self
        integer,              intent(in) :: h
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
        class(reconstructor), intent(in) :: self
        integer,              intent(in) :: i0(3)
        win_wraps = any(i0 < self%wlims(1)) .or. any(i0 + self%wdim - 1 > self%wlims(2))
    end function win_wraps

    ! whether the window lies wholly in the h < 0 half, clear of the wrapped Nyquist mate at wlims(1): the
    ! accumulators are read as their h >= 0 half, and the plane point's Friedel mate deposits the mirrored window
    pure logical function win_below_fold( self, i0 )
        class(reconstructor), intent(in) :: self
        integer,              intent(in) :: i0(3)
        win_below_fold = i0(1) + self%wdim - 1 < 0 .and. i0(1) > self%wlims(1)
    end function win_below_fold

    ! the k-interval kr of row h holding every window that reaches the layers rng(2) .. rng(3) along the index rng(1):
    ! nint(loc(idx)) - iwinsz in [lo - wdim + 1, hi]; a superset (row_k_interval)
    pure subroutine range_k_interval( self, h, rot, rng, kr )
        class(reconstructor), intent(in)  :: self
        integer,              intent(in)  :: h, rng(3)
        real(real32),         intent(in)  :: rot(3, 3)
        integer,              intent(out) :: kr(2)
        call row_k_interval(self, h, rot(1:2, rng(1)), [real(rng(2) - self%wdim + 1 + self%iwinsz, real32) - &
            &0.5_real32, real(rng(3) + self%iwinsz, real32) + 0.5_real32], kr)
    end subroutine range_k_interval

    ! the k-interval kr of row h holding every sample whose coordinate a + b k along an index (rc = that column's first
    ! two rows) lies in f(1) .. f(2), clipped to the disc: widened by the coordinate's rounding in k-steps, the whole
    ! row when the slope is lost in it; kr(1) > kr(2) when the row misses
    pure subroutine row_k_interval( self, h, rc, f, kr )
        class(reconstructor), intent(in)  :: self
        integer,              intent(in)  :: h
        real(real32),         intent(in)  :: rc(2), f(2)
        integer,              intent(out) :: kr(2)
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

    ! SIMPLE's window factors of the three taps per axis at nint(loc) - iwinsz .., each axis normalised by the
    ! reciprocal of its sum; a tap's weight is wx(i) (wy(j) wz(k)) (kbinterpol's apod_vecs_3d_fast)
    pure subroutine apod_vecs_3d_fast( self, loc, dep )
        class(reconstructor), intent(in)    :: self
        real(real32),         intent(in)    :: loc(3)
        type(window_deposit), intent(inout) :: dep
        real(real32) :: base(3), ww(3)
        integer      :: i
        base = real(nint(loc) - self%iwinsz, real32) - loc
        do i = 1, 3
            ww        = apod_fast(base + real(i - 1, real32))
            dep%wx(i) = ww(1)
            dep%wy(i) = ww(2)
            dep%wz(i) = ww(3)
        end do
        dep%wx = dep%wx * (1._real32 / sum(dep%wx))
        dep%wy = dep%wy * (1._real32 / sum(dep%wy))
        dep%wz = dep%wz * (1._real32 / sum(dep%wz))
    end subroutine apod_vecs_3d_fast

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

    ! B and D through one window into the half accumulators (a tap's h through hrow), restricted to the taps whose
    ! wrapped layer along the index rng(1) lies in rng(2) .. rng(3)
    pure subroutine scatter_window_pair_range( self, dep, rng, acc )
        class(reconstructor), intent(in)    :: self
        type(window_deposit), intent(in)    :: dep
        integer,              intent(in)    :: rng(3)
        type(raw_accum),      intent(inout) :: acc
        real(real32) :: wyz, w
        integer      :: di, dj, dk, hh, kk, mm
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
                wyz = dep%wy(dj) * dep%wz(dk)
                do di = 1, self%wdim
                    hh = self%hrow(dep%i0(1) + di - 1)
                    w  = dep%wx(di) * wyz
                    acc%b(hh, kk, mm) = acc%b(hh, kk, mm) + w * dep%bval
                    acc%d(hh, kk, mm) = acc%d(hh, kk, mm) + w * dep%dval
                end do
            end do
        end do
    end subroutine scatter_window_pair_range

    ! B and D through one window that does not wrap and starts above wlims(1), indexed directly, restricted to the
    ! taps whose layer along the index rng(1) lies in rng(2) .. rng(3)
    pure subroutine scatter_window_pair_nowrap_range( self, dep, rng, acc )
        class(reconstructor), intent(in)    :: self
        type(window_deposit), intent(in)    :: dep
        integer,              intent(in)    :: rng(3)
        type(raw_accum),      intent(inout) :: acc
        real(real32) :: wyz, w
        integer      :: di, dj, dk, h0, kk, mm, dj_lo, dj_hi, dk_lo, dk_hi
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
                kk  = dep%i0(2) + dj - 1
                wyz = dep%wy(dj) * dep%wz(dk)
                do di = 1, self%wdim
                    w = dep%wx(di) * wyz
                    acc%b(h0 + di - 1, kk, mm) = acc%b(h0 + di - 1, kk, mm) + w * dep%bval
                    acc%d(h0 + di - 1, kk, mm) = acc%d(h0 + di - 1, kk, mm) + w * dep%dval
                end do
            end do
        end do
    end subroutine scatter_window_pair_nowrap_range

end submodule mlxf_toy_reconstructor_accum
