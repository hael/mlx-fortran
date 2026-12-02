!@descr: the gridding reconstructor's benchmark: the design's probes, the accuracy, repeatability and driver of its forms at n = 160
! mlxf_test_exec test=bench_reconstructor suite=probe [item=all|scatter|coords|inputs|walk|argsort] |
! suite=accuracy [seed=1|2|3] [device=gpu|cpu] | suite=repeat [device=] | suite=driver [device=] [passes=9]. Accuracy:
! rows T3 (1,000 seeded planes) and T4 (1,000 of one orientation) of the graph form against the reference on its own
! coordinates, frozen on seed 1; repeat: three insertions from fresh objects, their digests and differing voxels;
! driver: one half of calc_3Drec (new_accumulator, two batches of 500, compress_exp, the copy out, kill). The probes, each
! printed with its numbers: mlx_scatter_add on the insertion's collision fixture (repeatability on each device over
! three runs, a digest per run for a second invocation, complex64 updates, seconds); the bits of the insertion's
! coordinate in a kernel (an explicit fma and the plain expression) against the host's statements on 1e6 seeded
! triples; a kernel object's inputs (a second call with inputs of another shape, a launch grid that is not a
! multiple of its threadgroup, complex64 input and output of the n = 160 lattice); the pull's null walk (one thread
! per voxel, the slab tests of a batch, the stored value written) with and without host-made tile lists; and
! mlx_argsort of 1.42e8 uint32 keys. A key the suite does not read stops the program.
module mlxf_bench_reconstructor
use, intrinsic :: iso_fortran_env,    only: int32, int64, real32, real64
use, intrinsic :: ieee_arithmetic,    only: ieee_fma
use mlxf,                             only: mlx_array, mlx_custom_kernel, mlx_custom_kernel_spec, mlx_from, mlx_to, &
                                            mlx_eval, mlx_synchronize, mlx_set_default_device, mlx_peak_memory, &
                                            mlx_reset_peak_memory, mlx_zeros, mlx_scatter_add, mlx_argsort, mlx_astype, &
                                            mlx_last_error, mlx_cache_memory, MLX_DEVICES, MLX_DTYPES
use mlxf_test_defs,                   only: MAXIMGBATCHSZ, POLAR_ROW_FACTOR, REC_INS_TOLERANCES, FIXTURE_COORD_TWO, &
                                            FIXTURE_COORD_FMA, REC_FORMS, REC_PULL_TILE, probe_case, parameters, &
                                            builder, ori, rec_partial, fplane_type, rec_ins_tolerance
use mlxf_oracle_insert_fixture,       only: seeded_case, pack_planes, oracle_insert, insert_reference
use mlxf_toy_reconstructor,           only: reconstructor
use mlxf_toy_reconstructor_workspace, only: pull_kernels_build
use mlxf_toy_matcher_3drec,           only: init_state_half_rec, update_state_half_rec, write_state_half_partial, &
                                            kill_state_half_rec
use mlxf_oracle_projection,           only: oracle_proj_stencil
use mlxf_test_utils,                  only: assert_true, assert_int, gpu_present, bits_equal, digest_bits, &
                                            wait_for_go_file
use mlxf_test_random,                 only: set_fixed_seed, seeded_random
implicit none
private

public :: run_bench_reconstructor

character(len=1), parameter :: NL         = achar(10)
real(real64),     parameter :: PI         = acos(-1._real64)
! the lattice of the accumulators: h from -HALO_LOW to n/2 + HALO, k and m from -(n/2 + HALO) to n/2 + HALO
integer,          parameter :: HALO_LOW   = 3
integer,          parameter :: HALO       = 2
! the boxes of the probes, the coordinates' triples, the keys of the sort
integer,          parameter :: N_SMALL    = 16
integer,          parameter :: N_LARGE    = 160
integer,          parameter :: NTRIPLE    = 1000000
integer(int64),   parameter :: NKEYS      = 142000000_int64
! the timed passes: NPASS evaluations, the first NDROP dropped, the median of the rest reported with its spread
integer,          parameter :: NPASS      = 9
integer,          parameter :: NDROP      = 3
! the numerator's scale and the floor under which a pixel's data count as nothing
real(real32),     parameter :: NUM_SCALE  = 4._real32
real(real32),     parameter :: DATA_FLOOR = 1.e-10_real32
! the slab tests of the pull: a voxel within SLAB_VOXEL of a plane copy can hear it; a tile of 8 x 8 x 8 voxels can
! when its centre is within SLAB_TILE (its half-diagonal 3.5 sqrt 3 plus SLAB_VOXEL, rounded up)
real(real32),     parameter :: SLAB_VOXEL = 2.599_real32
real(real32),     parameter :: SLAB_TILE  = 8.67_real32
integer,          parameter :: TILE       = 8
character(len=*), parameter :: ITEMS(6)   = [character(len=8) :: 'all', 'scatter', 'coords', 'inputs', 'walk', 'argsort']
character(len=*), parameter :: SUITES(4)  = [character(len=8) :: 'probe', 'accuracy', 'repeat', 'driver']
! the forms' fixture at n = 160: two batches of planes, in one half
integer,          parameter :: NP_FORMS   = 2 * MAXIMGBATCHSZ
! the host route's team in the bench
integer,          parameter :: NTHR_HOST  = 30

! the coordinate of decision 6 in a kernel: buffers row-major and 0-based; hk and rr hold (h, k) and (r1, r2) of a
! triple as two consecutive floats; locf the explicit fma, locp the plain expression
character(len=*), parameter :: SRC_COORDS = &
    &'const uint i = thread_position_in_grid.x;'//NL// &
    &'if (i >= uint(par[0])) return;'//NL// &
    &'const float h = hk[2 * i];'//NL// &
    &'const float k = hk[2 * i + 1];'//NL// &
    &'const float r1 = rr[2 * i];'//NL// &
    &'const float r2 = rr[2 * i + 1];'//NL// &
    &'locf[i] = metal::fma(k, r2, h * r1);'//NL// &
    &'locp[i] = h * r1 + k * r2;'

! a kernel object's inputs: one thread per voxel of the lattice (buffers row-major and 0-based, voxel
! v = x + NH (y + NK z)); par = (NH, NK, the plane copies NC); rot holds the copies' rows (2, 3, NC) in the Fortran
! order, element (i, a, p) at i + 2 a + 6 p; the outputs: the numerator times NC, the density plus the sum of the
! copies' first elements in order
character(len=*), parameter :: SRC_INPUTS = &
    &'const int NH = par[0];'//NL// &
    &'const int NK = par[1];'//NL// &
    &'const int NC = par[2];'//NL// &
    &'const uint3 gid = thread_position_in_grid;'//NL// &
    &'if (gid.x >= uint(NH) || gid.y >= uint(NK) || gid.z >= uint(NK)) return;'//NL// &
    &'const uint v = gid.x + uint(NH) * (gid.y + uint(NK) * gid.z);'//NL// &
    &'float s = 0.0f;'//NL// &
    &'for (int p = 0; p < NC; ++p) s += rot[6 * p];'//NL// &
    &'const complex64_t c = num[v];'//NL// &
    &'onum[v] = complex64_t(c.real * float(NC), c.imag * float(NC));'//NL// &
    &'odens[v] = dens[v] + s;'

! the null walk: one thread per voxel (buffers row-major and 0-based, voxel v = x + NH (y + NK z), logical
! coordinates (x - HL, y - HK, z - HK)); par = (NH, NK, NC, HL, HK, the tiles along x and y); the copies' rows as in
! SRC_INPUTS, the normal r1 x r2; each copy tested against the tile's centre (a test the group takes alike), then
! against the voxel; the stored value written (the test of the count against a value it never takes keeps the walk)
character(len=*), parameter :: WALK_HEAD = &
    &'const int NH = par[0];'//NL// &
    &'const int NK = par[1];'//NL// &
    &'const int NC = par[2];'//NL// &
    &'const int HL = par[3];'//NL// &
    &'const int HK = par[4];'//NL// &
    &'const uint3 gid = thread_position_in_grid;'//NL// &
    &'const bool act = gid.x < uint(NH) && gid.y < uint(NK) && gid.z < uint(NK);'//NL// &
    &'const float vx = float(int(gid.x) - HL);'//NL// &
    &'const float vy = float(int(gid.y) - HK);'//NL// &
    &'const float vz = float(int(gid.z) - HK);'//NL// &
    &'const uint3 grp = threadgroup_position_in_grid;'//NL// &
    &'const float cx = float(int(grp.x) * 8 - HL) + 3.5f;'//NL// &
    &'const float cy = float(int(grp.y) * 8 - HK) + 3.5f;'//NL// &
    &'const float cz = float(int(grp.z) * 8 - HK) + 3.5f;'//NL// &
    &'int ntile = 0;'//NL// &
    &'int cnt = 0;'//NL

character(len=*), parameter :: WALK_ALL = &
    &'for (int p = 0; p < NC; ++p) {'//NL// &
    &'  const uint o = 6 * uint(p);'//NL

character(len=*), parameter :: WALK_LIST = &
    &'const uint t = grp.x + uint(par[5]) * (grp.y + uint(par[6]) * grp.z);'//NL// &
    &'const int nt = tcount[t];'//NL// &
    &'for (int j = 0; j < nt; ++j) {'//NL// &
    &'  const uint o = 6 * uint(tlist[uint(j) + uint(NC) * t]);'//NL

character(len=*), parameter :: WALK_NORMAL = &
    &'  const float n0 = rot[o + 2] * rot[o + 5] - rot[o + 4] * rot[o + 3];'//NL// &
    &'  const float n1 = rot[o + 4] * rot[o + 1] - rot[o] * rot[o + 5];'//NL// &
    &'  const float n2 = rot[o] * rot[o + 3] - rot[o + 2] * rot[o + 1];'//NL

character(len=*), parameter :: WALK_TILE = &
    &'  if (metal::fabs(cx * n0 + cy * n1 + cz * n2) > 8.67f) continue;'//NL

character(len=*), parameter :: WALK_VOXEL = &
    &'  ++ntile;'//NL// &
    &'  if (metal::fabs(vx * n0 + vy * n1 + vz * n2) <= 2.599f) ++cnt;'//NL// &
    &'}'//NL// &
    &'if (!act) return;'//NL// &
    &'const uint v = gid.x + uint(NH) * (gid.y + uint(NK) * gid.z);'//NL

character(len=*), parameter :: WALK_WRITE = &
    &'float d = dens[v];'//NL// &
    &'if (cnt == 0x7fffffff) d = -d;'//NL// &
    &'onum[v] = num[v];'//NL// &
    &'odens[v] = d;'

character(len=*), parameter :: WALK_COUNT = &
    &'hits[2 * v] = ntile;'//NL// &
    &'hits[2 * v + 1] = cnt;'

! a form and device of the bench: its label, the label of the rows it is judged by, its form, its reference's
! coordinate rule
type :: rec_form_tag
    character(len=16) :: label = ''
    character(len=16) :: rows  = ''
    integer           :: form  = 0
    integer           :: rule  = 0
    integer           :: tile(3) = REC_PULL_TILE
end type rec_form_tag

! one insertion's expanded grids, flat, and the class's refusal
type :: rec_form_grids
    complex(real32),  allocatable :: gnum(:)
    real(real32),     allocatable :: gdens(:)
    character(len=:), allocatable :: msg
end type rec_form_grids

! the insertion's deposits of a case as one list: flat positions (0-based; the Fortran index is one more) and
! complex64 and float32 updates
type :: deposit_list
    integer(int32),  allocatable :: pos(:)
    complex(real32), allocatable :: num(:)
    real(real32),    allocatable :: den(:)
end type deposit_list

contains

    subroutine run_bench_reconstructor( suite, found )
        character(len=*), intent(in)  :: suite
        logical,          intent(out) :: found
        character(len=:), allocatable :: item
        type(probe_case)              :: small, large
        found = any(SUITES == suite)
        if( .not. found ) return
        call check_keys(suite)
        if( suite /= 'probe' )then
            call bench_forms(suite)
            return
        endif
        item = arg_item()
        if( .not. gpu_present() )then
            write(*,'(a)') 'bench_reconstructor: refused: the probes need the GPU'
            error stop 2
        endif
        write(*,'(a)') '**** bench_reconstructor suite=probe item='//item//' ****'
        if( item == 'all' .or. item == 'scatter' .or. item == 'inputs' .or. item == 'walk' ) &
            &large = seeded_case('seeded n=160, one batch', N_LARGE, MAXIMGBATCHSZ, .false.)
        if( item == 'all' .or. item == 'scatter' )then
            small = seeded_case('seeded n=16', N_SMALL, 64, .false.)
            call probe_scatter(small)
            call probe_scatter(large)
        endif
        if( item == 'all' .or. item == 'coords'  ) call probe_coords
        if( item == 'all' .or. item == 'inputs'  ) call probe_inputs(large)
        if( item == 'all' .or. item == 'walk'    ) call probe_walk(large)
        if( item == 'all' .or. item == 'argsort' ) call probe_argsort
    end subroutine run_bench_reconstructor

    ! ---- arguments ---------------------------------------------------------------------------------------------

    function arg_item() result(val)
        character(len=:), allocatable :: val
        character(len=512)            :: arg
        integer                       :: i
        val = 'all'
        do i = 1, command_argument_count()
            call get_command_argument(i, arg)
            if( index(arg, 'item=') == 1 ) val = trim(arg(6:))
        end do
        if( any(ITEMS == val) ) return
        write(*,'(a)') 'bench_reconstructor: item='//val//' is not one of all, scatter, coords, inputs, walk, argsort'
        error stop 2
    end function arg_item

    ! every key=value of the command line is one the suite reads; another stops the program with the key's name
    subroutine check_keys( suite )
        character(len=*), intent(in) :: suite
        character(len=512) :: arg
        character(len=64)  :: keys
        integer            :: i, ieq
        select case( suite )
            case( 'probe' )
                keys = ' item '
            case( 'accuracy' )
                keys = ' seed device form tile '
            case( 'driver' )
                keys = ' device passes form tile nparts part nthr go '
            case default
                keys = ' device form tile '
        end select
        do i = 1, command_argument_count()
            call get_command_argument(i, arg)
            ieq = index(arg, '=')
            if( ieq > 1 )then
                if( arg(1:ieq-1) == 'test' .or. arg(1:ieq-1) == 'suite' ) cycle
                if( index(keys, ' '//arg(1:ieq-1)//' ') > 0 ) cycle
            endif
            write(*,'(a)') 'bench_reconstructor: suite='//suite//' does not read '//trim(arg)//' (its keys:'// &
                &trim(keys)//')'
            error stop 2
        end do
    end subroutine check_keys

    function arg_str( key, dflt ) result(val)
        character(len=*), intent(in) :: key, dflt
        character(len=:), allocatable :: val
        character(len=512)            :: arg
        integer                       :: i
        val = dflt
        do i = 1, command_argument_count()
            call get_command_argument(i, arg)
            if( index(arg, key//'=') == 1 ) val = trim(arg(len(key)+2:))
        end do
    end function arg_str

    integer function arg_int( key, dflt )
        character(len=*), intent(in) :: key
        integer,          intent(in) :: dflt
        character(len=:), allocatable :: v
        integer                       :: ios
        arg_int = dflt
        v       = arg_str(key, '?')
        read(v, *, iostat=ios) arg_int
        if( ios /= 0 ) arg_int = dflt
    end function arg_int

    ! ---- shared helpers ----------------------------------------------------------------------------------------

    real(real64) function clock_s()
        integer(int64) :: c, rate
        call system_clock(c, rate)
        clock_s = real(c, real64) / real(rate, real64)
    end function clock_s

    ! the median of the passes after the first NDROP, and their least and largest
    function pass_stats( t ) result(s)
        real(real64), intent(in) :: t(:)
        real(real64) :: s(3), x(size(t) - NDROP), y
        integer      :: i, j, m
        x = t(NDROP+1:)
        m = size(x)
        do i = 2, m
            y = x(i)
            j = i - 1
            do while( j >= 1 )
                if( x(j) <= y ) exit
                x(j+1) = x(j)
                j = j - 1
            end do
            x(j+1) = y
        end do
        if( mod(m, 2) == 1 )then
            s(1) = x((m + 1) / 2)
        else
            s(1) = 0.5_real64 * (x(m / 2) + x(m / 2 + 1))
        endif
        s(2) = x(1)
        s(3) = x(m)
    end function pass_stats

    ! the 64-bit digest of float32 values' bit patterns, in order
    function digest_r32( x ) result(h)
        real(real32), intent(in) :: x(:)
        integer(int64) :: h
        h = 0_int64
        call digest_bits(h, transfer(x, 0_int32, size(x)))
    end function digest_r32

    function hex64( h ) result(s)
        integer(int64), intent(in) :: h
        character(len=16) :: s
        write(s, '(z16.16)') h
    end function hex64

    ! the lattice's extents of a box n: (NH, NK, NK)
    pure function lattice_dims( n ) result(d)
        integer, intent(in) :: n
        integer :: d(3)
        d = [n / 2 + HALO_LOW + HALO + 1, n + 2 * HALO + 1, n + 2 * HALO + 1]
    end function lattice_dims

    ! the copies' rows (2, 3, nc) of a case's rotations: r1 = R(1, :), r2 = R(2, :)
    function case_rows( cs ) result(rows)
        type(probe_case), intent(in) :: cs
        real(real32), allocatable :: rows(:,:,:)
        integer                   :: p
        allocate(rows(2, 3, size(cs%omega)))
        do p = 1, size(cs%omega)
            rows(1, :, p) = cs%rot(1, :, p)
            rows(2, :, p) = cs%rot(2, :, p)
        end do
    end function case_rows

    ! ---- 1. mlx_scatter_add on the collision fixture -----------------------------------------------------------

    ! the deposits of a case in the order the CPU's insertion makes them (plane, pixel, then m, k, h taps), from
    ! float32 coordinates with the oracle's stencil in double precision, each update rounded once
    subroutine case_deposits( cs, dl )
        type(probe_case),   intent(in)  :: cs
        type(deposit_list), intent(out) :: dl
        integer(int64) :: nd
        real(real32)   :: l32
        real(real64)   :: w(3, 3), ww
        integer        :: tap(3, 3), p, i, a, j1, j2, j3, d(3), hk2, cap
        d   = lattice_dims(cs%n)
        hk2 = cs%n / 2 + HALO
        cap = 27 * cs%npix * size(cs%omega)
        allocate(dl%pos(cap), dl%num(cap), dl%den(cap))
        nd = 0
        do p = 1, size(cs%omega)
            do i = 1, cs%npix
                if( abs(real(cs%c(i, p))) + abs(aimag(cs%c(i, p))) <= DATA_FLOOR .and. cs%q(i, p) <= DATA_FLOOR ) cycle
                do a = 1, 3
                    l32 = ieee_fma(cs%hk(2, i), cs%rot(2, a, p), cs%hk(1, i) * cs%rot(1, a, p))
                    call oracle_proj_stencil(real(l32, real64), tap(:, a), w(:, a))
                end do
                if( all(tap(:, 1) < 0) ) cycle
                do j3 = 1, 3
                    do j2 = 1, 3
                        do j1 = 1, 3
                            ww = w(j1, 1) * w(j2, 2) * w(j3, 3) * real(cs%omega(p), real64)
                            nd = nd + 1
                            dl%pos(nd) = int((tap(j1, 1) + HALO_LOW) + d(1) * ((tap(j2, 2) + hk2) + d(2) * &
                                &(tap(j3, 3) + hk2)), int32)
                            dl%num(nd) = cmplx(real(NUM_SCALE, real64) * ww * cmplx(cs%c(i, p), kind=real64), &
                                &kind=real32)
                            dl%den(nd) = real(ww * real(cs%q(i, p), real64), real32)
                        end do
                    end do
                end do
            end do
        end do
        dl%pos = dl%pos(1:nd)
        dl%num = dl%num(1:nd)
        dl%den = dl%den(1:nd)
    end subroutine case_deposits

    ! the deposits added by mlx_scatter_add on one device, three runs from the same inputs; the bits of runs 2 and 3
    ! against run 1, a digest of each run, the seconds of each run (from the resident inputs to the evaluated sums),
    ! the error against the deposits summed in double precision over the sum of their moduli
    subroutine probe_scatter( cs )
        type(probe_case), intent(in) :: cs
        type(deposit_list)           :: dl
        type(mlx_array)              :: pos, upn, upd, num0, den0, num, den
        complex(real32), allocatable :: gn(:), gn1(:)
        real(real32),    allocatable :: gd(:), gd1(:)
        complex(real64), allocatable :: rn(:)
        real(real64),    allocatable :: rd(:), sn(:)
        real(real64)                 :: t0, secs(3), errn, errd
        integer                      :: idev, irun, st, nvox, ndiff, j, d(3)
        integer(int64)               :: hd
        character(len=3)             :: dname
        character(len=320)           :: line
        d    = lattice_dims(cs%n)
        nvox = product(d)
        call case_deposits(cs, dl)
        allocate(rn(nvox), rd(nvox), sn(nvox), gn(nvox), gd(nvox), gn1(nvox), gd1(nvox))
        rn = (0._real64, 0._real64)
        rd = 0._real64
        sn = 0._real64
        do j = 1, size(dl%pos)
            rn(dl%pos(j) + 1) = rn(dl%pos(j) + 1) + cmplx(dl%num(j), kind=real64)
            rd(dl%pos(j) + 1) = rd(dl%pos(j) + 1) + real(dl%den(j), real64)
            sn(dl%pos(j) + 1) = sn(dl%pos(j) + 1) + abs(cmplx(dl%num(j), kind=real64))
        end do
        write(line,'(a,i0,a,i0,a,i0)') '  scatter_add '//trim(cs%name)//': planes ', size(cs%omega), ', positions ', &
            &size(dl%pos), ', voxels ', nvox
        write(*,'(a)') trim(line)
        do idev = 1, 2
            if( idev == 1 )then
                call mlx_set_default_device(MLX_DEVICES%cpu)
                dname = 'cpu'
            else
                call mlx_set_default_device(MLX_DEVICES%gpu)
                dname = 'gpu'
            endif
            pos  = mlx_from(dl%pos + 1_int32)
            upn  = mlx_from(reshape(dl%num, [1, size(dl%num)]))
            upd  = mlx_from(reshape(dl%den, [1, size(dl%den)]))
            num0 = mlx_zeros([nvox], dtype=MLX_DTYPES%complex64)
            den0 = mlx_zeros([nvox], dtype=MLX_DTYPES%float32)
            call mlx_eval([pos, upn, upd, num0, den0], status=st)
            ndiff = 0
            do irun = 1, 3
                call mlx_synchronize()
                t0  = clock_s()
                num = mlx_scatter_add(num0, pos, upn, 1)
                den = mlx_scatter_add(den0, pos, upd, 1)
                call mlx_eval([num, den], status=st)
                call mlx_synchronize()
                secs(irun) = clock_s() - t0
                call assert_true(st == 0, 'scatter_add '//trim(cs%name)//' on the '//dname// &
                    &': complex64 and float32 updates accepted and evaluated')
                if( st /= 0 )then
                    write(*,'(a)') '    refused: '//trim(mlx_last_error())
                    return
                endif
                call mlx_to(gn, num, status=st)
                call mlx_to(gd, den, status=st)
                hd = digest_r32([real(gn), aimag(gn), gd])
                if( irun == 1 )then
                    gn1 = gn
                    gd1 = gd
                else
                    ndiff = max(ndiff, count(.not. (bits_equal(real(gn), real(gn1)) .and. &
                        &bits_equal(aimag(gn), aimag(gn1)) .and. bits_equal(gd, gd1))))
                endif
                write(line,'(a,i0,a,f9.4,a)') '    '//dname//' run ', irun, ': seconds ', secs(irun), &
                    &', digest '//hex64(hd)
                write(*,'(a)') trim(line)
            end do
            errn = maxval(merge(abs(cmplx(gn1, kind=real64) - rn) / max(sn, tiny(1._real64)), 0._real64, sn > 0._real64))
            errd = maxval(merge(abs(real(gd1, real64) - rd) / max(rd, tiny(1._real64)), 0._real64, rd > 0._real64))
            write(line,'(a,i0,a,i0,a,es10.3,a,es10.3)') '    '//dname//': voxels whose bits differ from run 1 over runs '// &
                &'2 and 3: ', ndiff, ' of ', nvox, '; error against the double sum: numerator ', errn, ', density ', errd
            write(*,'(a)') trim(line)
        end do
        call mlx_set_default_device(MLX_DEVICES%gpu)
    end subroutine probe_scatter

    ! ---- 2. the coordinate's bits ------------------------------------------------------------------------------

    ! 1e6 seeded triples (h, k inside the disc of n = 160; r1, r2 the first and second rows' entries of one axis of
    ! a rotation uniform on the sphere); the kernel's fma and plain forms against the host's ieee_fma, the host's
    ! two roundings (each product and the sum rounded once, in double precision) and the double-precision statement
    ! of the fma (the product rounded once, the sum of the exact second product and it rounded once)
    subroutine probe_coords
        type(mlx_custom_kernel_spec) :: spec
        type(mlx_custom_kernel)      :: kern
        type(mlx_array), allocatable :: outs(:)
        type(mlx_array)              :: hkd, rrd, pard
        real(real32),    allocatable :: hk(:,:), rr(:,:), kf(:), kp(:), hf(:), hp(:), hd(:)
        real(real64)                 :: u(3), e(3), r(3, 3)
        integer                      :: i, a, st, nyq, h, k
        character(len=320)           :: line
        write(*,'(a)') '  coordinates: 1e6 seeded triples, the kernel''s statements against the host''s'
        call mlx_set_default_device(MLX_DEVICES%gpu)
        nyq = N_LARGE / 2
        allocate(hk(2, NTRIPLE), rr(2, NTRIPLE), hf(NTRIPLE), hp(NTRIPLE), hd(NTRIPLE), kf(NTRIPLE), kp(NTRIPLE))
        call set_fixed_seed(6001)
        i = 0
        do while( i < NTRIPLE )
            call seeded_random(u)
            h = int(u(1) * real(2 * nyq + 1, real64)) - nyq
            k = int(u(2) * real(nyq + 1, real64)) - nyq
            if( h * h + k * k > nyq * (nyq + 1) ) cycle
            i = i + 1
            call seeded_random(u)
            e = [2._real64 * PI * u(1), acos(2._real64 * u(2) - 1._real64), 2._real64 * PI * u(3)]
            r = euler_rotation(e)
            a = 1 + mod(i, 3)
            hk(:, i) = real([h, k], real32)
            rr(:, i) = real([r(1, a), r(2, a)], real32)
        end do
        do i = 1, NTRIPLE
            hf(i) = ieee_fma(hk(2, i), rr(2, i), hk(1, i) * rr(1, i))
            hp(i) = real(real(real(real(hk(1, i), real64) * real(rr(1, i), real64), real32), real64) + &
                &real(real(real(hk(2, i), real64) * real(rr(2, i), real64), real32), real64), real32)
            hd(i) = real(real(hk(2, i), real64) * real(rr(2, i), real64) + &
                &real(real(real(hk(1, i), real64) * real(rr(1, i), real64), real32), real64), real32)
        end do
        spec%name          = 'rec_probe_coords'
        spec%source        = SRC_COORDS
        spec%input_names   = [character(len=3) :: 'hk', 'rr', 'par']
        spec%output_names  = [character(len=4) :: 'locf', 'locp']
        spec%grid          = [NTRIPLE, 1, 1]
        spec%threadgroup   = [256, 1, 1]
        spec%output_shapes = [NTRIPLE, NTRIPLE]
        spec%output_dtypes = [MLX_DTYPES%float32, MLX_DTYPES%float32]
        kern = mlx_custom_kernel(spec)
        hkd  = mlx_from(hk)
        rrd  = mlx_from(rr)
        pard = mlx_from([NTRIPLE])
        call kern%apply([hkd, rrd, pard], outs, st)
        if( st == 0 ) call mlx_eval(outs, status=st)
        call assert_true(st == 0, 'coordinates: the kernel builds and runs')
        if( st /= 0 )then
            write(*,'(a)') '    refused: '//trim(mlx_last_error())
            return
        endif
        call mlx_to(kf, outs(1), status=st)
        call mlx_to(kp, outs(2), status=st)
        write(line,'(4(a,i0))') '    differing bits: kernel fma vs host ieee_fma ', count(.not. bits_equal(kf, hf)), &
            &'; kernel plain vs host ieee_fma ', count(.not. bits_equal(kp, hf)), '; kernel plain vs host two '// &
            &'roundings ', count(.not. bits_equal(kp, hp)), '; kernel fma vs host double statement ', &
            &count(.not. bits_equal(kf, hd))
        write(*,'(a)') trim(line)
        write(line,'(2(a,i0))') '    host: ieee_fma vs two roundings ', count(.not. bits_equal(hf, hp)), &
            &'; ieee_fma vs double statement ', count(.not. bits_equal(hf, hd))
        write(*,'(a)') trim(line)
        call kern%kill()
    end subroutine probe_coords

    ! R = Rz(e3) Ry(e2) Rz(e1), angles in radians
    pure function euler_rotation( e ) result(r)
        real(real64), intent(in) :: e(3)
        real(real64) :: r(3, 3), r1(3, 3), r2(3, 3), r3(3, 3)
        r1 = reshape([cos(e(1)), -sin(e(1)), 0._real64, sin(e(1)), cos(e(1)), 0._real64, 0._real64, 0._real64, &
            &1._real64], [3, 3])
        r2 = reshape([cos(e(2)), 0._real64, sin(e(2)), 0._real64, 1._real64, 0._real64, -sin(e(2)), 0._real64, &
            &cos(e(2))], [3, 3])
        r3 = reshape([cos(e(3)), -sin(e(3)), 0._real64, sin(e(3)), cos(e(3)), 0._real64, 0._real64, 0._real64, &
            &1._real64], [3, 3])
        r = matmul(r3, matmul(r2, r1))
    end function euler_rotation

    ! ---- 3. a kernel object's inputs ---------------------------------------------------------------------------

    ! one object over the lattice of n = 160 with threadgroups of 8 x 8 x 8: a grid of the lattice's own extents
    ! (not a multiple of the threadgroup) and the grid padded to whole threadgroups; each called with 500, 250 and 1
    ! plane copies (inputs of another shape, the count in par), complex64 input and output of every voxel
    subroutine probe_inputs( cs )
        type(probe_case), intent(in) :: cs
        integer :: d(3)
        d = lattice_dims(cs%n)
        call inputs_grid(cs, d, 'the lattice''s extents')
        call inputs_grid(cs, TILE * ((d + TILE - 1) / TILE), 'padded to whole threadgroups')
    end subroutine probe_inputs

    subroutine inputs_grid( cs, grid, label )
        type(probe_case), intent(in) :: cs
        integer,          intent(in) :: grid(3)
        character(len=*), intent(in) :: label
        type(mlx_custom_kernel_spec) :: spec
        type(mlx_custom_kernel)      :: kern
        type(mlx_array), allocatable :: outs(:)
        type(mlx_array)              :: numd, densd, rowd, pard
        complex(real32), allocatable :: num(:), onum(:), want_n(:)
        real(real32),    allocatable :: dens(:), odens(:), rows(:,:,:), want_d(:)
        real(real32)                 :: s
        real(real64)                 :: x(2)
        integer                      :: d(3), nvox, i, ic, nc, st, p, nbad
        integer, parameter           :: NCS(3) = [500, 250, 1]
        character(len=320)           :: line
        call mlx_set_default_device(MLX_DEVICES%gpu)
        d    = lattice_dims(cs%n)
        nvox = product(d)
        allocate(num(nvox), dens(nvox), onum(nvox), odens(nvox))
        call set_fixed_seed(6002)
        do i = 1, nvox
            call seeded_random(x)
            num(i)  = cmplx(2._real64 * x(1) - 1._real64, 2._real64 * x(2) - 1._real64, real32)
            dens(i) = real(x(1) * x(2), real32)
        end do
        rows = case_rows(cs)
        spec%name          = 'rec_probe_inputs'
        spec%source        = SRC_INPUTS
        spec%input_names   = [character(len=4) :: 'num', 'dens', 'rot', 'par']
        spec%output_names  = [character(len=5) :: 'onum', 'odens']
        spec%grid          = grid
        spec%threadgroup   = [TILE, TILE, TILE]
        spec%output_shapes = [nvox, nvox]
        spec%output_dtypes = [MLX_DTYPES%complex64, MLX_DTYPES%float32]
        kern  = mlx_custom_kernel(spec)
        numd  = mlx_from(num)
        densd = mlx_from(dens)
        do ic = 1, size(NCS)
            nc = NCS(ic)
            rowd = mlx_from(rows(:, :, 1:nc))
            pard = mlx_from([d(1), d(2), nc])
            call kern%apply([numd, densd, rowd, pard], outs, st)
            if( st == 0 ) call mlx_eval(outs, status=st)
            if( st /= 0 )then
                write(*,'(a,i0,a)') '    inputs, grid '//label//', ', nc, ' copies: refused: '//trim(mlx_last_error())
                call assert_true(.false., 'inputs: grid '//label//' runs')
                return
            endif
            call mlx_to(onum, outs(1), status=st)
            call mlx_to(odens, outs(2), status=st)
            s = 0._real32
            do p = 1, nc
                s = s + rows(1, 1, p)
            end do
            want_n = cmplx(real(num) * real(nc, real32), aimag(num) * real(nc, real32), real32)
            want_d = dens + s
            nbad   = count(.not. (bits_equal(real(onum), real(want_n)) .and. bits_equal(aimag(onum), aimag(want_n)) &
                &.and. bits_equal(odens, want_d)))
            write(line,'(a,3(i0,a),i0,a,i0,a,i0)') '    inputs, grid '//label//' (', grid(1), ', ', grid(2), ', ', &
                &grid(3), ') by (8, 8, 8), ', nc, ' copies through the same object: voxels not as expected ', nbad, &
                &' of ', nvox
            write(*,'(a)') trim(line)
            call assert_true(nbad == 0, 'inputs: grid '//label//', every voxel written as expected')
        end do
        call kern%kill()
    end subroutine inputs_grid

    ! ---- 4. the null walk --------------------------------------------------------------------------------------

    ! the walk's kernel: all copies tested per thread, or the tile's list; count adds the counts' output
    function walk_spec( d, lists, count_hits ) result(spec)
        integer, intent(in) :: d(3)
        logical, intent(in) :: lists, count_hits
        type(mlx_custom_kernel_spec) :: spec
        integer                      :: nvox
        nvox = product(d)
        spec%name = 'rec_probe_walk'
        if( lists )then
            spec%source      = WALK_HEAD//WALK_LIST//WALK_NORMAL//WALK_VOXEL
            spec%input_names = [character(len=6) :: 'num', 'dens', 'rot', 'par', 'tcount', 'tlist']
            spec%name        = spec%name//'_lists'
        else
            spec%source      = WALK_HEAD//WALK_ALL//WALK_NORMAL//WALK_TILE//WALK_VOXEL
            spec%input_names = [character(len=6) :: 'num', 'dens', 'rot', 'par']
        endif
        if( count_hits )then
            spec%source        = spec%source//WALK_COUNT
            spec%name          = spec%name//'_count'
            spec%output_names  = [character(len=4) :: 'hits']
            spec%output_shapes = [2, nvox]
            spec%output_ranks  = [2]
            spec%output_dtypes = [MLX_DTYPES%int32]
        else
            spec%source        = spec%source//WALK_WRITE
            spec%output_names  = [character(len=5) :: 'onum', 'odens']
            spec%output_shapes = [nvox, nvox]
            spec%output_dtypes = [MLX_DTYPES%complex64, MLX_DTYPES%float32]
        endif
        spec%grid        = TILE * ((d + TILE - 1) / TILE)
        spec%threadgroup = [TILE, TILE, TILE]
    end function walk_spec

    ! the tile lists of the copies (host, double precision): per tile the copies whose slab meets its centre's
    ! reach, in order
    subroutine tile_lists( d, rows, tcount, tlist )
        integer,                     intent(in)  :: d(3)
        real(real32),                intent(in)  :: rows(:,:,:)
        integer(int32), allocatable, intent(out) :: tcount(:)
        integer(int32), allocatable, intent(out) :: tlist(:,:)
        real(real64), allocatable :: nrm(:,:)
        real(real64)              :: c(3), r1(3), r2(3)
        integer                   :: nt(3), tx, ty, tz, t, p, nc, hk2
        nc  = size(rows, 3)
        nt  = (d + TILE - 1) / TILE
        hk2 = (d(2) - 1) / 2
        allocate(nrm(3, nc), tcount(product(nt)), tlist(nc, product(nt)))
        do p = 1, nc
            r1 = real(rows(1, :, p), real64)
            r2 = real(rows(2, :, p), real64)
            nrm(:, p) = [r1(2) * r2(3) - r1(3) * r2(2), r1(3) * r2(1) - r1(1) * r2(3), r1(1) * r2(2) - r1(2) * r2(1)]
        end do
        tcount = 0
        tlist  = 0
        do tz = 0, nt(3) - 1
            do ty = 0, nt(2) - 1
                do tx = 0, nt(1) - 1
                    t = 1 + tx + nt(1) * (ty + nt(2) * tz)
                    c = real([tx * TILE - HALO_LOW, ty * TILE - hk2, tz * TILE - hk2], real64) + 3.5_real64
                    do p = 1, nc
                        if( abs(dot_product(c, nrm(:, p))) > real(SLAB_TILE, real64) ) cycle
                        tcount(t) = tcount(t) + 1
                        tlist(tcount(t), t) = p - 1
                    end do
                end do
            end do
        end do
    end subroutine tile_lists

    ! the walk at n = 160 over one batch of copies, all copies per thread and with tile lists: the counts (copies
    ! that reach a tile, copies a voxel hears), the stored value written back unchanged, NPASS timed evaluations
    subroutine probe_walk( cs )
        type(probe_case), intent(in) :: cs
        type(mlx_custom_kernel)      :: kall, klist, kcount
        type(mlx_array), allocatable :: outs(:)
        type(mlx_array)              :: numd, densd, rowd, pard, tcd, tld
        complex(real32), allocatable :: num(:), onum(:)
        real(real32),    allocatable :: dens(:), odens(:), rows(:,:,:)
        integer(int32),  allocatable :: tcount(:), tlist(:,:), hits(:,:)
        real(real64)                 :: t0, tl, tall(NPASS), tlst(NPASS), x(2), sa(3), sl(3)
        integer                      :: d(3), nt(3), nvox, i, st, nc
        logical                      :: same
        character(len=320)           :: line
        call mlx_set_default_device(MLX_DEVICES%gpu)
        d    = lattice_dims(cs%n)
        nt   = (d + TILE - 1) / TILE
        nvox = product(d)
        nc   = size(cs%omega)
        rows = case_rows(cs)
        allocate(num(nvox), dens(nvox), onum(nvox), odens(nvox))
        call set_fixed_seed(6003)
        do i = 1, nvox
            call seeded_random(x)
            num(i)  = cmplx(x(1), x(2), real32)
            dens(i) = real(x(2), real32)
        end do
        t0 = clock_s()
        call tile_lists(d, rows, tcount, tlist)
        tl = clock_s() - t0
        write(line,'(a,i0,a,3(i0,a),f8.2,a,f9.5,a)') '  null walk, n=160, ', nc, ' copies, tiles ', nt(1), ' x ', &
            &nt(2), ' x ', nt(3), ' (', real(sum(int(tcount, int64)), real64) / real(size(tcount), real64), &
            &' copies a tile on the host''s lists, made in ', tl, ' s)'
        write(*,'(a)') trim(line)
        numd  = mlx_from(num)
        densd = mlx_from(dens)
        rowd  = mlx_from(rows)
        pard  = mlx_from([d(1), d(2), nc, HALO_LOW, d(2) / 2, nt(1), nt(2)])
        tcd   = mlx_from(tcount)
        tld   = mlx_from(tlist)
        call mlx_eval([numd, densd, rowd, pard, tcd, tld], status=st)
        kcount = mlx_custom_kernel(walk_spec(d, .false., .true.))
        call kcount%apply([numd, densd, rowd, pard], outs, st)
        if( st == 0 ) call mlx_eval(outs, status=st)
        call assert_true(st == 0, 'null walk: the counting kernel runs')
        if( st /= 0 )then
            write(*,'(a)') '    refused: '//trim(mlx_last_error())
            return
        endif
        allocate(hits(2, nvox))
        call mlx_to(hits, outs(1), status=st)
        write(line,'(a,f8.2,a,f8.3,a,f6.3)') '    per voxel (mean): copies that pass the tile''s test ', &
            &real(sum(int(hits(1, :), int64)), real64) / real(nvox, real64), ', copies that pass the voxel''s test ', &
            &real(sum(int(hits(2, :), int64)), real64) / real(nvox, real64), '; fraction of a tile''s passes ', &
            &real(sum(int(hits(2, :), int64)), real64) / real(max(1_int64, sum(int(hits(1, :), int64))), real64)
        write(*,'(a)') trim(line)
        kall  = mlx_custom_kernel(walk_spec(d, .false., .false.))
        klist = mlx_custom_kernel(walk_spec(d, .true., .false.))
        do i = 1, NPASS
            call mlx_synchronize()
            t0 = clock_s()
            call kall%apply([numd, densd, rowd, pard], outs, st)
            if( st == 0 ) call mlx_eval(outs, status=st)
            call mlx_synchronize()
            tall(i) = clock_s() - t0
            if( st /= 0 ) exit
            if( i == 1 )then
                call mlx_to(onum, outs(1), status=st)
                call mlx_to(odens, outs(2), status=st)
                same = all(bits_equal(real(onum), real(num))) .and. all(bits_equal(aimag(onum), aimag(num))) .and. &
                    &all(bits_equal(odens, dens))
                call assert_true(same, 'null walk, all copies: the stored values written back unchanged')
            endif
            call mlx_synchronize()
            t0 = clock_s()
            call klist%apply([numd, densd, rowd, pard, tcd, tld], outs, st)
            if( st == 0 ) call mlx_eval(outs, status=st)
            call mlx_synchronize()
            tlst(i) = clock_s() - t0
            if( st /= 0 ) exit
            if( i == 1 )then
                call mlx_to(onum, outs(1), status=st)
                call mlx_to(odens, outs(2), status=st)
                same = all(bits_equal(real(onum), real(num))) .and. all(bits_equal(aimag(onum), aimag(num))) .and. &
                    &all(bits_equal(odens, dens))
                call assert_true(same, 'null walk, tile lists: the stored values written back unchanged')
            endif
        end do
        call assert_true(st == 0, 'null walk: both kernels run')
        if( st /= 0 )then
            write(*,'(a)') '    refused: '//trim(mlx_last_error())
            return
        endif
        sa = pass_stats(tall)
        sl = pass_stats(tlst)
        write(line,'(a,i0,a,3(f9.5,a))') '    seconds per batch of ', nc, ' copies, all copies per thread: median ', &
            &sa(1), ' (', sa(2), ' to ', sa(3), ')'
        write(*,'(a)') trim(line)
        write(line,'(a,i0,a,3(f9.5,a))') '    seconds per batch of ', nc, ' copies, tile lists:            median ', &
            &sl(1), ' (', sl(2), ' to ', sl(3), ')'
        write(*,'(a)') trim(line)
        call kall%kill()
        call klist%kill()
        call kcount%kill()
    end subroutine probe_walk

    ! ---- 5. mlx_argsort ----------------------------------------------------------------------------------------

    ! NKEYS seeded uint32 keys over the n = 160 lattice's voxels, sorted once on the GPU: the seconds, MLX's peak
    ! memory over the keys' own bytes, and that the keys come out in order
    subroutine probe_argsort
        type(mlx_array)             :: keys, idx
        integer(int32), allocatable :: hkeys(:), hidx(:)
        real(real64)                :: t0, secs, peak, x
        integer(int64)              :: i, nbad
        integer                     :: st, nvox
        character(len=320)          :: line
        call mlx_set_default_device(MLX_DEVICES%gpu)
        nvox = product(lattice_dims(N_LARGE))
        allocate(hkeys(NKEYS), hidx(NKEYS))
        call set_fixed_seed(6004)
        do i = 1, NKEYS
            call seeded_random(x)
            hkeys(i) = int(x * real(nvox, real64), int32)
        end do
        keys = mlx_astype(mlx_from(hkeys), MLX_DTYPES%uint32)
        call mlx_eval(keys, status=st)
        call mlx_synchronize()
        call mlx_reset_peak_memory()
        t0  = clock_s()
        idx = mlx_argsort(keys)
        call mlx_eval(idx, status=st)
        call mlx_synchronize()
        secs = clock_s() - t0
        peak = real(mlx_peak_memory(), real64)
        call assert_true(st == 0, 'argsort of 1.42e8 uint32 keys runs')
        if( st /= 0 )then
            write(*,'(a)') '    refused: '//trim(mlx_last_error())
            return
        endif
        idx = mlx_astype(idx, MLX_DTYPES%int32)
        call mlx_to(hidx, idx, status=st)
        nbad = 0
        do i = 2, NKEYS
            if( hkeys(hidx(i)) < hkeys(hidx(i-1)) ) nbad = nbad + 1
        end do
        write(line,'(a,i0,a,f9.4,a,es11.4,a,es11.4,a,i0)') '  argsort of ', NKEYS, ' uint32 keys on the gpu: seconds ', &
            &secs, ', MLX peak ', peak, ' B (the keys ', 4._real64 * real(NKEYS, real64), ' B); keys out of order ', nbad
        write(*,'(a)') trim(line)
        call assert_true(nbad == 0, 'argsort: the keys come out in order')
    end subroutine probe_argsort

    ! ---- the forms at n = 160: accuracy, repeatability, the driver -----------------------------------------------

    subroutine bench_forms( suite )
        character(len=*), intent(in) :: suite
        character(len=:), allocatable :: dname, fname
        integer                       :: dev, seed, form
        dname = arg_str('device', 'gpu')
        if( dname /= 'gpu' .and. dname /= 'cpu' )then
            write(*,'(a)') 'bench_reconstructor: device='//dname//' is not gpu or cpu'
            error stop 2
        endif
        dev   = MLX_DEVICES%gpu
        fname = arg_str('form', 'pull')
        if( dname == 'cpu' )then
            dev   = MLX_DEVICES%cpu
            fname = arg_str('form', 'graph')
        endif
        select case( fname )
            case( 'graph' )
                form = REC_FORMS%graph
            case( 'pull' )
                form = REC_FORMS%pull
                ! a pull MLX refuses would fall back to the graph form and be timed under the wrong name
                if( .not. pull_kernels_build() )then
                    write(*,'(a)') 'bench_reconstructor: refused: form=pull: MLX refuses the pull''s kernels here (no '//&
                        &'source of its backend; form=graph runs)'
                    error stop 2
                endif
            case( 'null' )
                form = REC_FORMS%null
            case default
                write(*,'(a)') 'bench_reconstructor: form='//fname//' is not graph, pull or null'
                error stop 2
        end select
        if( form /= REC_FORMS%graph .and. dname /= 'gpu' )then
            write(*,'(a)') 'bench_reconstructor: refused: the pull and the null insertion run on the GPU'
            error stop 2
        endif
        if( .not. gpu_present() )then
            write(*,'(a)') 'bench_reconstructor: refused: a session without a GPU cannot allocate'
            error stop 2
        endif
        call mlx_set_default_device(dev)
        seed = arg_int('seed', 1)
        write(*,'(a,i0,a)') '**** bench_reconstructor suite='//suite//' form='//fname//' device='//dname//' seed=', &
            &seed, ' ****'
        select case( suite )
            case( 'accuracy' )
                call forms_accuracy(form_tag(fname, dname, form), seed)
            case( 'repeat' )
                call forms_repeat(form_tag(fname, dname, form))
            case default
                call forms_driver(form_tag(fname, dname, form), arg_int('passes', NPASS))
        end select
    end subroutine bench_forms

    ! the threadgroup of key tile=AxBxC (REC_PULL_TILE when absent)
    function arg_tile() result(t)
        integer           :: t(3)
        character(len=:), allocatable :: v
        character(len=64) :: buf
        integer           :: i1, i2, ios
        t = REC_PULL_TILE
        v = arg_str('tile', '')
        if( len(v) == 0 ) return
        i1 = index(v, 'x')
        i2 = index(v, 'x', back=.true.)
        ios = 1
        if( i1 > 1 .and. i2 > i1 )then
            buf = v(1:i1-1)//' '//v(i1+1:i2-1)//' '//v(i2+1:)
            read(buf, *, iostat=ios) t
        endif
        if( ios /= 0 )then
            write(*,'(a)') 'bench_reconstructor: tile='//v//' is not AxBxC'
            error stop 2
        endif
    end function arg_tile

    ! a form and device: its label, the label of the rows it is judged by (the pull by the graph form's of the GPU),
    ! its form code and the coordinate rule of its reference
    function form_tag( fname, dname, form ) result(t)
        character(len=*), intent(in) :: fname, dname
        integer,          intent(in) :: form
        type(rec_form_tag) :: t
        t%label = fname//' '//dname
        t%rows  = t%label
        t%form  = form
        t%rule  = FIXTURE_COORD_TWO
        t%tile  = arg_tile()
        if( any(t%tile /= REC_PULL_TILE) ) t%label = trim(t%label)//' '//arg_str('tile', '')
        if( form /= REC_FORMS%graph .and. form /= REC_FORMS%null )then
            t%rows = 'graph gpu'
            t%rule = FIXTURE_COORD_FMA
        endif
    end function form_tag

    ! the builder of a case: its planes prepared as SIMPLE packs them, every orientation in state 1 and half 0 with
    ! its weight, the identity as the point group
    function case_builder( cs ) result(build)
        type(probe_case), intent(in) :: cs
        type(builder) :: build
        integer       :: i
        build%fpls = pack_planes(cs)
        allocate(build%spproj_field(size(cs%omega)))
        do i = 1, size(cs%omega)
            build%spproj_field(i)%rmat  = cs%rot(:, :, i)
            build%spproj_field(i)%state = 1
            build%spproj_field(i)%eo    = 0
            build%spproj_field(i)%w     = cs%omega(i)
        end do
        build%pgrpsyms%nsym  = 1
        allocate(build%pgrpsyms%rmats(3, 3, 1), source=0._real32)
        build%pgrpsyms%rmats(1, 1, 1) = 1._real32
        build%pgrpsyms%rmats(2, 2, 1) = 1._real32
        build%pgrpsyms%rmats(3, 3, 1) = 1._real32
    end function case_builder

    ! the expanded grids of one insertion of a builder's planes in batches of batch planes, on the form (the host
    ! route when form is negative), flat in g; g%msg the class's refusal
    subroutine insert_all( build, ft, batch, g )
        type(builder),        intent(in)  :: build
        type(rec_form_tag),   intent(in)  :: ft
        integer,              intent(in)  :: batch
        type(rec_form_grids), intent(out) :: g
        type(reconstructor)          :: rec
        complex(real32), allocatable :: c3(:,:,:)
        real(real32),    allocatable :: d3(:,:,:)
        integer                      :: b0, b1, np
        np = size(build%spproj_field)
        if( ft%form < 0 )then
            call rec%new_accumulator(parameters(box=N_LARGE, nthr=NTHR_HOST, l_mlx=.false.), expand=.true.)
        else
            call rec%new_accumulator(parameters(box=N_LARGE), expand=.true.)
            call rec%set_insert_form(ft%form, tile=ft%tile)
        endif
        do b0 = 1, np, batch
            b1 = min(np, b0 + batch - 1)
            call rec%insert_planes_batch(build%pgrpsyms, build%spproj_field(b0:b1), build%fpls(b0:b1), &
                &build%spproj_field(b0:b1)%w)
        end do
        call rec%get_exp(c3, d3)
        g%msg   = rec%message()
        g%gnum  = reshape(c3, [size(c3)])
        g%gdens = reshape(d3, [size(d3)])
        call rec%kill()
    end subroutine insert_all

    ! a row's frozen tolerance (zero: none)
    function row_tol( name ) result(t)
        character(len=*), intent(in) :: name
        type(rec_ins_tolerance) :: t
        integer                 :: k
        t = rec_ins_tolerance(name, 0._real64, 0._real64)
        do k = 1, size(REC_INS_TOLERANCES)
            if( trim(REC_INS_TOLERANCES(k)%name) == trim(name) ) t = REC_INS_TOLERANCES(k)
        end do
    end function row_tol

    ! T3 (seeded) and T4 (one orientation): the form against the reference on its own coordinates and, reported,
    ! against the oracle, judged by its rows; for the pull, reported: the voxels whose bits differ from the host
    ! route's and from the graph form's on the GPU
    subroutine forms_accuracy( ft, seed )
        type(rec_form_tag), intent(in) :: ft
        integer,            intent(in) :: seed
        type(probe_case)              :: cs
        type(builder)                 :: build
        type(rec_form_grids)          :: g, gh, gg
        complex(real64),  allocatable :: onum(:), rnum(:)
        real(real64),     allocatable :: odens(:), scale(:), rdens(:)
        character(len=:), allocatable :: row
        type(rec_ins_tolerance)       :: t
        real(real64)                  :: e(2), eo(2)
        integer                       :: icase, k
        character(len=320)            :: line
        do icase = 1, 2
            if( icase == 1 )then
                cs  = seeded_case('seeded n=160', N_LARGE, NP_FORMS, .false., seed=seed)
                row = 'T3'
            else
                cs  = seeded_case('one orientation n=160', N_LARGE, NP_FORMS, .true., seed=seed)
                row = 'T4'
            endif
            build = case_builder(cs)
            call insert_all(build, ft, MAXIMGBATCHSZ, g)
            call assert_true(len(g%msg) == 0, 'accuracy '//row//' '//trim(ft%label)//': the form inserts: '//g%msg)
            if( len(g%msg) > 0 ) return
            call oracle_insert(cs, onum, odens, scale)
            call insert_reference(cs, ft%rule, rnum, rdens)
            e  = errors_vs(g%gnum, g%gdens, rnum, rdens, scale)
            eo = errors_vs(g%gnum, g%gdens, onum, odens, scale)
            write(line,'(a,i0,a,2es17.9,a,2es11.3,a,i0)') '    '//row//' '//trim(ft%label)//' seed=', seed, &
                &': against its coordinates numerator, density ', e, '; against the oracle (reported) ', eo, &
                &'; pixels near a tie given no data ', cs%ntie
            write(*,'(a)') trim(line)
            do k = 1, 2
                t = row_tol(row//' '//trim(ft%rows)//' '//trim(merge('num ', 'dens', k == 1)))
                call assert_true(t%frozen > 0._real64 .and. e(k) <= POLAR_ROW_FACTOR * t%frozen .and. &
                    &POLAR_ROW_FACTOR * t%frozen <= t%ceiling, trim(ft%label)//' '//trim(t%name)//': within its '// &
                    &'frozen tolerance, which lies under its ceiling')
            end do
            if( ft%form == REC_FORMS%graph .or. ft%form == REC_FORMS%null ) cycle
            call insert_all(build, rec_form_tag(form=-1), MAXIMGBATCHSZ, gh)
            call insert_all(build, rec_form_tag(form=REC_FORMS%graph), MAXIMGBATCHSZ, gg)
            write(line,'(a,i0,a,i0,a,i0)') '    '//row//' '//trim(ft%label)//': voxels whose bits differ from the '// &
                &'host route''s ', ndiff_of(g, gh), ', from the graph form''s ', ndiff_of(g, gg), ' of ', size(g%gdens)
            write(*,'(a)') trim(line)
        end do
    end subroutine forms_accuracy

    ! the voxels whose bits differ between two runs' grids
    integer function ndiff_of( a, b )
        type(rec_form_grids), intent(in) :: a, b
        ndiff_of = count(.not. (bits_equal(real(a%gnum), real(b%gnum)) .and. bits_equal(aimag(a%gnum), &
            &aimag(b%gnum)) .and. bits_equal(a%gdens, b%gdens)))
    end function ndiff_of

    ! a form's largest numerator and density errors over the sum of |terms| and over the reference density
    function errors_vs( gnum, gdens, rnum, rdens, scale ) result(e)
        complex(real32), intent(in) :: gnum(:)
        real(real32),    intent(in) :: gdens(:)
        complex(real64), intent(in) :: rnum(:)
        real(real64),    intent(in) :: rdens(:), scale(:)
        real(real64) :: e(2)
        e(1) = maxval(merge(abs(cmplx(gnum, kind=real64) - rnum) / max(scale, tiny(1._real64)), 0._real64, &
            &scale > 0._real64))
        e(2) = maxval(merge(abs(real(gdens, real64) - rdens) / max(rdens, tiny(1._real64)), 0._real64, &
            &rdens > 0._real64))
    end function errors_vs

    ! three insertions of the seeded fixture (seed 1) from fresh objects: each one's digest of the grids' bit
    ! patterns and the voxels whose bits differ from the first; for the pull, the gates of repeatability and of the
    ! batch splits (batches of 250 and of 1 plane give the bits of batches of 500)
    subroutine forms_repeat( ft )
        type(rec_form_tag), intent(in) :: ft
        type(builder)        :: build
        type(rec_form_grids) :: g1, g
        integer(int64)       :: h
        integer              :: irun, ndiff, ib
        integer, parameter   :: SPLITS(2) = [250, 1]
        character(len=240)   :: line
        build = case_builder(seeded_case('seeded n=160', N_LARGE, NP_FORMS, .false., seed=1))
        do irun = 1, 3
            call insert_all(build, ft, MAXIMGBATCHSZ, g)
            call assert_true(len(g%msg) == 0, 'repeat '//trim(ft%label)//': the form inserts: '//g%msg)
            if( len(g%msg) > 0 ) return
            h = digest_r32([real(g%gnum), aimag(g%gnum), g%gdens])
            if( irun == 1 ) g1 = g
            ndiff = ndiff_of(g, g1)
            write(line,'(a,i0,a,i0,a,i0)') '    repeat '//trim(ft%label)//' run ', irun, ': digest '//hex64(h)// &
                &', voxels whose bits differ from run 1 ', ndiff, ' of ', size(g%gdens)
            write(*,'(a)') trim(line)
            if( ft%form /= REC_FORMS%graph ) call assert_int(0, ndiff, 'repeat '//trim(ft%label)//': an insertion '// &
                &'from a fresh object gives the bits of the first')
        end do
        if( ft%form == REC_FORMS%graph ) return
        if( any(ft%tile /= REC_PULL_TILE) )then
            call insert_all(build, rec_form_tag(form=REC_FORMS%pull), MAXIMGBATCHSZ, g)
            ndiff = ndiff_of(g, g1)
            write(line,'(a,i0)') '    the pull with tiles of 8x8x8: digest '//hex64(digest_r32([real(g%gnum), &
                &aimag(g%gnum), g%gdens]))//', voxels whose bits differ from this tile shape ', ndiff
            write(*,'(a)') trim(line)
            call assert_int(0, ndiff, 'repeat '//trim(ft%label)//': the tile shape gives the bits of the default')
        endif
        do ib = 1, size(SPLITS)
            call insert_all(build, ft, SPLITS(ib), g)
            ndiff = ndiff_of(g, g1)
            write(line,'(a,i0,a,a,a,i0)') '    batches of ', SPLITS(ib), ' planes: digest ', &
                &hex64(digest_r32([real(g%gnum), aimag(g%gnum), g%gdens])), ', voxels whose bits differ from '// &
                &'batches of 500 ', ndiff
            write(*,'(a)') trim(line)
            call assert_int(0, ndiff, 'repeat '//trim(ft%label)//': batches of a different split give the bits')
        end do
    end subroutine forms_repeat

    ! one half of calc_3Drec on the seeded fixture: new_accumulator, two batches of 500, compress_exp and the copy
    ! out, kill, on the form; passes timed, the first NDROP (at most passes - 1) dropped, the median of the total
    ! and of each stage reported with the total's spread
    subroutine forms_driver( ft, passes )
        type(rec_form_tag), intent(in) :: ft
        integer,            intent(in) :: passes
        type(builder)                 :: build
        type(rec_partial)             :: parts
        type(reconstructor)           :: recvol
        real(real64),     allocatable :: t(:), stg(:,:)
        integer,          allocatable :: nk(:)
        real(real64)                  :: t0, st(3), ms
        integer                       :: ip, ibatch, b1, nd, i, j
        integer,          allocatable :: pinds(:)
        character(len=320)            :: line
        character(len=*), parameter   :: STAGES(6) = [character(len=12) :: 'construction', 'packing', 'submission', &
            &'evaluation', 'compression', 'copy out']
        build = case_builder(seeded_case('seeded n=160', N_LARGE, NP_FORMS, .false., seed=1))
        pinds = [(i, i = 1, NP_FORMS)]
        allocate(parts%cmat(N_LARGE / 2 + 1, N_LARGE, N_LARGE, 2), parts%rho(N_LARGE / 2 + 1, N_LARGE, N_LARGE, 2))
        parts%msg = ''
        allocate(t(max(passes, 2)), stg(6, max(passes, 2)), nk(max(passes, 2)))
        if( len_trim(arg_str('go', '')) > 0 )then
            call driver_part(ft, build, pinds, passes)
            return
        endif
        do ip = 1, size(t)
            call mlx_synchronize()
            t0 = clock_s()
            call init_state_half_rec(parameters(box=N_LARGE), build, recvol)
            call recvol%set_insert_form(ft%form, tile=ft%tile)
            do ibatch = 1, NP_FORMS, MAXIMGBATCHSZ
                b1 = min(NP_FORMS, ibatch + MAXIMGBATCHSZ - 1)
                call update_state_half_rec(1, 0, build, b1 - ibatch + 1, pinds(ibatch:b1), recvol)
            end do
            call write_state_half_partial(parameters(box=N_LARGE), recvol, 1, 0, parts)
            stg(:, ip) = recvol%stage_seconds()
            nk(ip)     = recvol%kernels_made()
            call kill_state_half_rec(recvol)
            t(ip) = clock_s() - t0
            call assert_true(len(parts%msg) == 0, 'driver '//trim(ft%label)//': one half of calc_3Drec: '//parts%msg)
            write(line,'(a,i0,a,f10.4)') '    driver '//trim(ft%label)//' pass ', ip, ': seconds ', t(ip)
            write(*,'(a)') trim(line)
        end do
        nd = min(NDROP, size(t) - 1)
        st = pass_stats_n(t, nd)
        write(line,'(a,i0,a,i0,a,3(f10.4,a),f10.5)') '    driver '//trim(ft%label)//': median of ', size(t) - nd, &
            &' passes after ', nd, ': seconds per half ', st(1), ' (', st(2), ' to ', st(3), '); per batch of 500 ', &
            &st(1) / 2._real64
        write(*,'(a)') trim(line)
        write(line,'(a,es12.4)') '    driver '//trim(ft%label)//': plane copies per second ', real(NP_FORMS, real64) / &
            &st(1)
        write(*,'(a)') trim(line)
        write(line,'(a,i0,a,f10.5,a,f10.5,a,f10.5,a,f10.5)') '    driver '//trim(ft%label)//': kernel objects made a '// &
            &'half ', nk(1), '; the first pass (a fresh process) construction ', stg(1, 1), ' s, evaluation ', &
            &stg(4, 1), ' s; the median pass construction ', pass_stats_n_med(stg(1, :), nd), ' s, evaluation ', &
            &pass_stats_n_med(stg(4, :), nd)
        write(*,'(a)') trim(line)
        do j = 1, 6
            ms = pass_stats_n_med(stg(j, :), nd)
            write(line,'(a,f10.5)') '    driver '//trim(ft%label)//': split '//STAGES(j)//' median seconds per half ', ms
            write(*,'(a)') trim(line)
        end do
    end subroutine forms_driver

    ! one half of calc_3Drec on the form, as one process of scripts/run_parts.sh: a warm pass, the go file, the timed
    ! passes; a row of ./bench_reconstructor.tsv with the rate (plane copies per second over the best pass) in column
    ! 20, the copies in 21, MLX's peak and cache in 26 and 27 and the median pass in 30
    subroutine driver_part( ft, build, pinds, passes )
        type(rec_form_tag), intent(in) :: ft
        type(builder),      intent(in) :: build
        integer,            intent(in) :: pinds(:), passes
        type(rec_partial)         :: parts
        type(reconstructor)       :: recvol
        real(real64), allocatable :: t(:)
        real(real64)              :: t0, peak, cache, s(3)
        character(len=24)         :: cols(30)
        integer                   :: ip, ibatch, b1, u, p
        logical                   :: l_old
        allocate(parts%cmat(N_LARGE / 2 + 1, N_LARGE, N_LARGE, 2), parts%rho(N_LARGE / 2 + 1, N_LARGE, N_LARGE, 2))
        parts%msg = ''
        allocate(t(0:max(passes, 1)))
        write(*,'(a,i0,a,i0)') '    part ', arg_int('part', 1), ' of ', arg_int('nparts', 1)
        do ip = 0, size(t) - 1
            if( ip == 1 )then
                call mlx_reset_peak_memory()
                call wait_for_go_file(arg_str('go', ''), arg_int('part', 1), 'bench_reconstructor')
            endif
            call mlx_synchronize()
            t0 = clock_s()
            call init_state_half_rec(parameters(box=N_LARGE), build, recvol)
            call recvol%set_insert_form(ft%form, tile=ft%tile)
            do ibatch = 1, NP_FORMS, MAXIMGBATCHSZ
                b1 = min(NP_FORMS, ibatch + MAXIMGBATCHSZ - 1)
                call update_state_half_rec(1, 0, build, b1 - ibatch + 1, pinds(ibatch:b1), recvol)
            end do
            call write_state_half_partial(parameters(box=N_LARGE), recvol, 1, 0, parts)
            call kill_state_half_rec(recvol)
            t(ip) = clock_s() - t0
        end do
        call assert_true(len(parts%msg) == 0, 'driver part '//trim(ft%label)//': one half of calc_3Drec: '//parts%msg)
        peak  = real(mlx_peak_memory(), real64)
        cache = real(mlx_cache_memory(), real64)
        s     = pass_stats_n(t(1:), 0)
        write(*,'(a,i0,a,es11.4,a,es11.4,a)') '    passes ', size(t) - 1, ', best ', minval(t(1:)), ' s, median ', s(1), ' s'
        cols     = '-'
        cols(1)  = 'driver'
        cols(2)  = ft%label
        cols(5)  = int_str(arg_int('nparts', 1))
        cols(6)  = int_str(arg_int('part', 1))
        cols(7)  = int_str(size(t) - 1)
        cols(10) = es_str(minval(t(1:)))
        cols(20) = es_str(real(NP_FORMS, real64) / minval(t(1:)))
        cols(21) = es_str(real(NP_FORMS, real64))
        cols(26) = es_str(peak)
        cols(27) = es_str(cache)
        cols(30) = es_str(s(1))
        inquire(file='bench_reconstructor.tsv', exist=l_old)
        open(newunit=u, file='bench_reconstructor.tsv', position='append', action='write')
        if( .not. l_old )then
            write(u,'(*(a))') 'suite', achar(9), 'form', (achar(9)//'-', p = 3, 4), achar(9), 'nparts', achar(9), 'part', &
                &achar(9), 'passes', (achar(9)//'-', p = 8, 9), achar(9), 'best_s', (achar(9)//'-', p = 11, 19), achar(9), &
                &'copies_per_s', achar(9), 'copies', (achar(9)//'-', p = 22, 25), achar(9), 'mlx_peak_B', achar(9), &
                &'mlx_cache_B', (achar(9)//'-', p = 28, 29), achar(9), 'median_s'
        endif
        write(u,'(*(a))') trim(cols(1)), (achar(9)//trim(cols(p)), p = 2, size(cols))
        close(u)
    end subroutine driver_part

    function int_str( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function int_str

    function es_str( x ) result(s)
        real(real64), intent(in) :: x
        character(len=:), allocatable :: s
        character(len=24)             :: b
        write(b, '(es14.6)') x
        s = trim(adjustl(b))
    end function es_str

    real(real64) function pass_stats_n_med( t, nd )
        real(real64), intent(in) :: t(:)
        integer,      intent(in) :: nd
        real(real64) :: s(3)
        s = pass_stats_n(t, nd)
        pass_stats_n_med = s(1)
    end function pass_stats_n_med

    ! the median, least and largest of the passes after the first nd
    function pass_stats_n( t, nd ) result(s)
        real(real64), intent(in) :: t(:)
        integer,      intent(in) :: nd
        real(real64) :: s(3), x(size(t) - nd), y
        integer      :: i, j, m
        x = t(nd+1:)
        m = size(x)
        do i = 2, m
            y = x(i)
            j = i - 1
            do while( j >= 1 )
                if( x(j) <= y ) exit
                x(j+1) = x(j)
                j = j - 1
            end do
            x(j+1) = y
        end do
        if( mod(m, 2) == 1 )then
            s(1) = x((m + 1) / 2)
        else
            s(1) = 0.5_real64 * (x(m / 2) + x(m / 2 + 1))
        endif
        s(2) = x(1)
        s(3) = x(m)
    end function pass_stats_n

end module mlxf_bench_reconstructor
