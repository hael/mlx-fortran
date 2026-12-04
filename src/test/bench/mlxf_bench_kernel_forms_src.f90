!@descr: the kernel-forms benchmark's Metal sources and their specs: the probe's kernels, the insertion probe's kernel the sizes suite takes, and the alternative forms
! The current forms are not here: the benchmark builds them from the toys' own spec functions, and a form derived
! from a current one (the tail without its compensation) is derived from that spec's source at run time. Every
! source sees MLX's layout, row-major and 0-based; sizes come from the inputs' shapes or from template integers.
module mlxf_bench_kernel_forms_src
use, intrinsic :: iso_fortran_env, only: real32, real64
use mlxf,                       only: mlx_custom_kernel_spec, MLX_DTYPES
use mlxf_test_defs,             only: polarft_tile_spec, probe_case, KBWINSZ, KBALPHA
use mlxf_toy_polarft_workspace, only: tail_spec
implicit none
private

public :: group_sum_spec, simd_probe_spec, tgmem_probe_spec, tail_simd_spec, tail_plain_spec, reduce_spec
public :: sizes_in_input, select_spec, probe_spec, window_coefficients

character(len=1), parameter :: NL            = achar(10)
! the forms of the reduction, by index: serial, serial compensated, the threadgroup tree
integer,          parameter :: REDUCE_SERIAL = 0
integer,          parameter :: REDUCE_KAHAN  = 1
integer,          parameter :: REDUCE_TREE   = 2

! ---- the probe ----
! the group sum: each thread stores its value in the group's array, then a tree halves the active threads with a
! barrier after every level; thread 0 writes the group's sum. The array holds the largest group, 1,024 floats
character(len=*), parameter :: GROUP_LOAD = &
    &'threadgroup float sh[1024];'//NL// &
    &'const uint t = thread_position_in_threadgroup.x;'//NL// &
    &'const uint n = threads_per_threadgroup.x;'//NL// &
    &'const uint g = threadgroup_position_in_grid.x;'//NL// &
    &'sh[t] = x[g * n + t];'//NL

character(len=*), parameter :: GROUP_BARRIER = 'threadgroup_barrier(mem_flags::mem_threadgroup);'//NL

character(len=*), parameter :: GROUP_LEVEL = &
    &'for (uint s = n / 2; s > 0; s >>= 1) {'//NL// &
    &'  if (t < s) sh[t] += sh[t + s];'//NL

character(len=*), parameter :: GROUP_TAIL = '}'//NL//'if (t == 0) out[g] = sh[0];'

! the SIMD-group functions: per thread its lane, its SIMD group, the group's width, then the sum, the minimum, the
! inclusive prefix sum and the value of the mirrored lane 31 - lane, written as res[7 i + k]
character(len=*), parameter :: SIMD_SOURCE = &
    &'const uint i = thread_position_in_grid.x;'//NL// &
    &'const uint lane = thread_index_in_simdgroup;'//NL// &
    &'const float v = x[i];'//NL// &
    &'res[7 * i] = float(lane);'//NL// &
    &'res[7 * i + 1] = float(simdgroup_index_in_threadgroup);'//NL// &
    &'res[7 * i + 2] = float(threads_per_simdgroup);'//NL// &
    &'res[7 * i + 3] = simd_sum(v);'//NL// &
    &'res[7 * i + 4] = simd_min(v);'//NL// &
    &'res[7 * i + 5] = simd_prefix_inclusive_sum(v);'//NL// &
    &'res[7 * i + 6] = simd_shuffle(v, ushort(31 - lane));'

! a threadgroup array of NF floats (a template): filled with its indices by the group, then read mirrored
character(len=*), parameter :: TGMEM_SOURCE = &
    &'threadgroup float sh[NF];'//NL// &
    &'const uint t = thread_position_in_threadgroup.x;'//NL// &
    &'for (uint j = t; j < uint(NF); j += threads_per_threadgroup.x) sh[j] = float(j);'//NL// &
    &'threadgroup_barrier(mem_flags::mem_threadgroup);'//NL// &
    &'out[t] = sh[uint(NF) - 1 - t] + x[t];'

! ---- the tail: one SIMD group of 32 lanes per pair ----
! the pair of the group and its constants, as the current tail reads them (rows (nrots, rt, bt) are MLX's
! [bt, rt, nrots]); nr is the rotations every sweep visits
character(len=*), parameter :: T1_HEAD = &
    &'const uint lane = thread_index_in_simdgroup;'//NL// &
    &'const uint e = thread_position_in_grid.x / 32;'//NL// &
    &'const uint nrots = raw_shape[2];'//NL// &
    &'const uint rt = raw_shape[1];'//NL// &
    &'if (e >= raw_shape[0] * rt) return;'//NL// &
    &'const uint nr = nrots;'//NL// &
    &'const uint base = e * nrots;'//NL// &
    &'const float w = iw[e / rt];'//NL// &
    &'const float tmp = temps[e / rt];'//NL// &
    &'const float uu = u[e];'//NL// &
    &'const float dmax = par[0];'//NL// &
    &'const float dbad = par[1];'//NL// &
    &'const float dvalid = par[2];'//NL// &
    &'const float cut = par[3];'//NL// &
    &'const float flr = par[4];'//NL

! each lane's first minimum over its rotations lane, lane + 32, ...; the group's minimum, then the least rotation
! of the lanes that hold it (the first minimum of the row; none valid: rotation 0)
character(len=*), parameter :: T1_MIN = &
    &'float lmin = dbad;'//NL// &
    &'uint limin = 0xFFFFFFFFu;'//NL// &
    &'for (uint i = lane; i < nr; i += 32) {'//NL// &
    &'  float d = fma(raw[base + i], w, 1.0f);'//NL// &
    &'  if (!(d <= dmax)) d = dbad;'//NL// &
    &'  if (d < dvalid && d < lmin) { lmin = d; limin = i; }'//NL// &
    &'}'//NL// &
    &'const float dmin = simd_min(lmin);'//NL// &
    &'uint imin = simd_min((limin != 0xFFFFFFFFu && lmin == dmin) ? limin : 0xFFFFFFFFu);'//NL// &
    &'if (imin == 0xFFFFFFFFu) imin = 0;'//NL

! the weight of rotation i into wgt, ok when it counts (valid and below the cutoff), as the current tail's
character(len=*), parameter :: T1_WEIGHT = &
    &'    float d = fma(raw[base + i], w, 1.0f);'//NL// &
    &'    if (!(d <= dmax)) d = dbad;'//NL// &
    &'    if (d < dvalid) {'//NL// &
    &'      const float a = (d - dmin) * tmp;'//NL// &
    &'      if (a < cut) { wgt = metal::precise::exp(-a); ok = true; }'//NL// &
    &'    }'//NL

! W from the lanes' partial sums; the draw over blocks of 32 rotations in order: the block's inclusive prefix
! sums on the carry, the least lane whose counted weight reaches the target; lane 0 writes the entry
character(len=*), parameter :: T1_DRAW = &
    &'float ls = 0.0f;'//NL// &
    &'for (uint i = lane; i < nr; i += 32) {'//NL// &
    &'  float wgt = 0.0f;'//NL// &
    &'  bool ok = false;'//NL// &
    &'  {'//NL//T1_WEIGHT//'  }'//NL// &
    &'  ls += wgt;'//NL// &
    &'}'//NL// &
    &'const float tgt = metal::max(uu * simd_sum(ls), flr);'//NL// &
    &'uint pick = imin;'//NL// &
    &'float carry = 0.0f;'//NL// &
    &'for (uint k0 = 0; k0 < nr; k0 += 32) {'//NL// &
    &'  const uint i = k0 + lane;'//NL// &
    &'  float wgt = 0.0f;'//NL// &
    &'  bool ok = false;'//NL// &
    &'  if (i < nr) {'//NL//T1_WEIGHT//'  }'//NL// &
    &'  const float pre = carry + simd_prefix_inclusive_sum(wgt);'//NL// &
    &'  const uint hit = simd_min((ok && pre >= tgt) ? lane : 32u);'//NL// &
    &'  if (hit < 32u) { pick = k0 + hit; break; }'//NL// &
    &'  carry = simd_broadcast(pre, ushort(31));'//NL// &
    &'}'//NL// &
    &'if (lane == 0) {'//NL// &
    &'  float dp = fma(raw[base + pick], w, 1.0f);'//NL// &
    &'  if (!(dp <= dmax)) dp = dbad;'//NL// &
    &'  dists[e] = dp;'//NL// &
    &'  irots[e] = int(pick) + 1;'//NL// &
    &'}'

! the current tail's compensated step, and the plain sum that replaces it
character(len=*), parameter :: KAHAN_STEP = &
    &'  float y = metal::precise::exp(-a) - c;'//NL// &
    &'  float t = s + y;'//NL// &
    &'  c = (t - s) - y;'//NL// &
    &'  s = t;'//NL

character(len=*), parameter :: PLAIN_STEP = '  s += metal::precise::exp(-a);'//NL

! ---- the reduction: NS sums per evaluation e of the terms x[e, j] y[j, k] over j ----
character(len=*), parameter :: R_HEAD = &
    &'const uint ne = x_shape[0];'//NL// &
    &'const uint nt = x_shape[1];'//NL

! one thread per evaluation, the terms in index order, a register accumulator per sum
character(len=*), parameter :: R0_BODY = &
    &'const uint e = thread_position_in_grid.x;'//NL// &
    &'if (e >= ne) return;'//NL// &
    &'float acc[NS];'//NL// &
    &'for (uint k = 0; k < uint(NS); ++k) acc[k] = 0.0f;'//NL// &
    &'for (uint j = 0; j < nt; ++j) {'//NL// &
    &'  const float xv = x[e * nt + j];'//NL// &
    &'  for (uint k = 0; k < uint(NS); ++k) acc[k] += xv * y[j * uint(NS) + k];'//NL// &
    &'}'//NL// &
    &'for (uint k = 0; k < uint(NS); ++k) out[e * uint(NS) + k] = acc[k];'

! the same with a compensated sum per accumulator
character(len=*), parameter :: R1_BODY = &
    &'const uint e = thread_position_in_grid.x;'//NL// &
    &'if (e >= ne) return;'//NL// &
    &'float acc[NS];'//NL// &
    &'float cmp[NS];'//NL// &
    &'for (uint k = 0; k < uint(NS); ++k) { acc[k] = 0.0f; cmp[k] = 0.0f; }'//NL// &
    &'for (uint j = 0; j < nt; ++j) {'//NL// &
    &'  const float xv = x[e * nt + j];'//NL// &
    &'  for (uint k = 0; k < uint(NS); ++k) {'//NL// &
    &'    const float v = xv * y[j * uint(NS) + k] - cmp[k];'//NL// &
    &'    const float t = acc[k] + v;'//NL// &
    &'    cmp[k] = (t - acc[k]) - v;'//NL// &
    &'    acc[k] = t;'//NL// &
    &'  }'//NL// &
    &'}'//NL// &
    &'for (uint k = 0; k < uint(NS); ++k) out[e * uint(NS) + k] = acc[k];'

! one threadgroup of TG threads per evaluation: each thread's partials over the terms t, t + TG, ...; simd_sum
! per SIMD group into the group's array; after the barrier thread 0 adds the NSG SIMD sums in index order
character(len=*), parameter :: R2_PARTIALS = &
    &'threadgroup float sh[NSG * NS];'//NL// &
    &'const uint e = threadgroup_position_in_grid.x;'//NL// &
    &'const uint t = thread_position_in_threadgroup.x;'//NL// &
    &'const uint lane = thread_index_in_simdgroup;'//NL// &
    &'const uint sg = simdgroup_index_in_threadgroup;'//NL// &
    &'float acc[NS];'//NL// &
    &'for (uint k = 0; k < uint(NS); ++k) acc[k] = 0.0f;'//NL// &
    &'for (uint j = t; j < nt; j += uint(TG)) {'//NL// &
    &'  const float xv = x[e * nt + j];'//NL// &
    &'  for (uint k = 0; k < uint(NS); ++k) acc[k] += xv * y[j * uint(NS) + k];'//NL// &
    &'}'//NL// &
    &'for (uint k = 0; k < uint(NS); ++k) {'//NL// &
    &'  const float v = simd_sum(acc[k]);'//NL// &
    &'  if (lane == 0) sh[sg * uint(NS) + k] = v;'//NL// &
    &'}'//NL

character(len=*), parameter :: R2_TOTAL = &
    &'if (t == 0) {'//NL// &
    &'  for (uint k = 0; k < uint(NS); ++k) {'//NL// &
    &'    float s = 0.0f;'//NL// &
    &'    for (uint g = 0; g < uint(NSG); ++g) s += sh[g * uint(NS) + k];'//NL// &
    &'    out[e * uint(NS) + k] = s;'//NL// &
    &'  }'//NL// &
    &'}'

! ---- the selection: the K best (largest) of each particle's column of the table, MLX's [npart, nref] ----
! the insertion of value v at reference r into the descending list (bv, bi) of K, by strict comparison: an equal
! value never displaces an earlier one, so ties keep the lower index
character(len=*), parameter :: SEL_INSERT = &
    &'  if (v > bv[K - 1]) {'//NL// &
    &'    int j = K - 1;'//NL// &
    &'    while (j > 0 && v > bv[j - 1]) { bv[j] = bv[j - 1]; bi[j] = bi[j - 1]; --j; }'//NL// &
    &'    bv[j] = v;'//NL// &
    &'    bi[j] = int(r);'//NL// &
    &'  }'//NL

character(len=*), parameter :: SEL_INIT = &
    &'const uint nref = t_shape[1];'//NL// &
    &'float bv[K];'//NL// &
    &'int bi[K];'//NL// &
    &'for (int j = 0; j < K; ++j) { bv[j] = -INFINITY; bi[j] = 0; }'//NL

! one thread per particle: its column in index order, then its list written as (K, npart), 1-based indices
character(len=*), parameter :: E2_SOURCE = &
    &'const uint p = thread_position_in_grid.x;'//NL// &
    &'if (p >= t_shape[0]) return;'//NL//SEL_INIT// &
    &'for (uint r = 0; r < nref; ++r) {'//NL// &
    &'  const float v = t[p * nref + r];'//NL//SEL_INSERT// &
    &'}'//NL// &
    &'for (int j = 0; j < K; ++j) { val[p * K + j] = bv[j]; idx[p * K + j] = bi[j] + 1; }'

! one SIMD group per particle: each lane's list over the references lane, lane + 32, ...; then K rounds of the
! merge: the largest head, of the lanes holding it the lowest index, whose lane advances; lane 0 writes
character(len=*), parameter :: E3_SOURCE = &
    &'const uint lane = thread_index_in_simdgroup;'//NL// &
    &'const uint p = thread_position_in_grid.x / 32;'//NL// &
    &'if (p >= t_shape[0]) return;'//NL//SEL_INIT// &
    &'for (uint r = lane; r < nref; r += 32) {'//NL// &
    &'  const float v = t[p * nref + r];'//NL//SEL_INSERT// &
    &'}'//NL// &
    &'int h = 0;'//NL// &
    &'for (int j = 0; j < K; ++j) {'//NL// &
    &'  const float hv = (h < K) ? bv[h] : -INFINITY;'//NL// &
    &'  const int hi = (h < K) ? bi[h] : 0x7FFFFFFF;'//NL// &
    &'  const float m = simd_max(hv);'//NL// &
    &'  const int wi = simd_min((hv == m) ? hi : 0x7FFFFFFF);'//NL// &
    &'  if (hv == m && hi == wi) ++h;'//NL// &
    &'  if (lane == 0) { val[p * K + j] = m; idx[p * K + j] = wi + 1; }'//NL// &
    &'}'

! ---- the insertion probe: one thread per (pixel, plane) adds its 27 weighted deposits ----
! the oracle's accumulators: h from -HALO_LOW to n/2 + HALO, k and m from -(n/2 + HALO) to n/2 + HALO; the window's
! polynomial terms
integer,          parameter :: HALO_LOW = 3
integer,          parameter :: HALO     = 2
integer,          parameter :: NCOEF    = 15
real(real64),     parameter :: PI       = acos(-1._real64)

! the deposits of one thread: the source the two kernels share, then the atomic and the plain additions
character(len=*), parameter :: SRC_HEAD = &
    &'const uint i = thread_position_in_grid.x;'//NL// &
    &'const uint p = thread_position_in_grid.y;'//NL// &
    &'if (i >= uint(NPIX)) return;'//NL// &
    &'const float h = hk[2 * i];'//NL// &
    &'const float k = hk[2 * i + 1];'//NL// &
    &'const complex64_t cv = c[i + uint(NPIX) * p];'//NL// &
    &'const float qv = q[i + uint(NPIX) * p];'//NL// &
    &'if (metal::fabs(cv.real) + metal::fabs(cv.imag) <= 1.0e-10f && qv <= 1.0e-10f) return;'//NL// &
    &'const float om = omega[p];'//NL// &
    &'const float twoow = coef[15];'//NL// &
    &'const float oneow = coef[16];'//NL// &
    &'int t0[3];'//NL// &
    &'float w[3][3];'//NL// &
    &'for (int a = 0; a < 3; ++a) {'//NL// &
    &'  const float loc = h * rot[9 * p + 3 * a] + k * rot[9 * p + 3 * a + 1];'//NL// &
    &'  const float b = metal::sign(loc) * metal::floor(metal::fabs(loc) + 0.5f);'//NL// &
    &'  t0[a] = int(b) - 1;'//NL// &
    &'  const float base = float(t0[a]) - loc;'//NL// &
    &'  float s = 0.0f;'//NL// &
    &'  for (int j = 0; j < 3; ++j) {'//NL// &
    &'    const float x = base + float(j);'//NL// &
    &'    const float qq = twoow * x;'//NL// &
    &'    const float u = metal::max(0.0f, 1.0f - qq * qq);'//NL// &
    &'    float pp = coef[14];'//NL// &
    &'    for (int cc = 13; cc >= 0; --cc) pp = pp * u + coef[cc];'//NL// &
    &'    w[a][j] = oneow * pp;'//NL// &
    &'    s += w[a][j];'//NL// &
    &'  }'//NL// &
    &'  for (int j = 0; j < 3; ++j) w[a][j] = w[a][j] / s;'//NL// &
    &'}'//NL// &
    &'if (t0[0] + 2 < 0) return;'//NL// &
    &'for (int l = 0; l < 3; ++l) {'//NL// &
    &'  for (int j = 0; j < 3; ++j) {'//NL// &
    &'    for (int a = 0; a < 3; ++a) {'//NL// &
    &'      const float ww = w[0][a] * w[1][j] * w[2][l];'//NL// &
    &'      const uint v = uint(t0[0] + a + HL) + uint(NH) * (uint(t0[1] + j + HK) + uint(NK) * uint(t0[2] + l + HK));'// &
    &NL// &
    &'      const float fn = ww * 4.0f * om;'//NL// &
    &'      const float fd = ww * om;'//NL

character(len=*), parameter :: SRC_ATOMIC = &
    &'      atomic_fetch_add_explicit(&num[2 * v], fn * cv.real, memory_order_relaxed);'//NL// &
    &'      atomic_fetch_add_explicit(&num[2 * v + 1], fn * cv.imag, memory_order_relaxed);'//NL// &
    &'      atomic_fetch_add_explicit(&dens[v], fd * qv, memory_order_relaxed);'//NL

character(len=*), parameter :: SRC_PLAIN = &
    &'      num[2 * v] = num[2 * v] + fn * cv.real;'//NL// &
    &'      num[2 * v + 1] = num[2 * v + 1] + fn * cv.imag;'//NL// &
    &'      dens[v] = dens[v] + fd * qv;'//NL

character(len=*), parameter :: SRC_TAIL = '    }'//NL//'  }'//NL//'}'

contains

    ! ---- the probe ---------------------------------------------------------------------------------------------

    ! the group sum's kernel for ng groups of tg threads (tg a power of two, at most 1,024)
    function group_sum_spec( ng, tg ) result(spec)
        integer, intent(in) :: ng, tg
        type(mlx_custom_kernel_spec) :: spec
        spec%name          = 'forms_probe_group_sum'
        spec%source        = GROUP_LOAD//GROUP_BARRIER//GROUP_LEVEL//'  '//GROUP_BARRIER//GROUP_TAIL
        spec%input_names   = [character(len=1) :: 'x']
        spec%output_names  = [character(len=3) :: 'out']
        spec%grid          = [ng * tg, 1, 1]
        spec%threadgroup   = [tg, 1, 1]
        spec%output_shapes = [ng]
        spec%output_ranks  = [1]
        spec%output_dtypes = [MLX_DTYPES%float32]
    end function group_sum_spec

    ! the SIMD probe's kernel: n threads in threadgroups of tg, nout values per thread as (nout, n)
    function simd_probe_spec( n, tg, nout ) result(spec)
        integer, intent(in) :: n, tg, nout
        type(mlx_custom_kernel_spec) :: spec
        spec%name          = 'forms_probe_simd'
        spec%source        = SIMD_SOURCE
        spec%input_names   = [character(len=1) :: 'x']
        spec%output_names  = [character(len=3) :: 'res']
        spec%grid          = [n, 1, 1]
        spec%threadgroup   = [tg, 1, 1]
        spec%output_shapes = [nout, n]
        spec%output_ranks  = [2]
        spec%output_dtypes = [MLX_DTYPES%float32]
    end function simd_probe_spec

    ! a threadgroup array of nbytes bytes, one group of nthr threads
    function tgmem_probe_spec( nbytes, nthr ) result(spec)
        integer, intent(in) :: nbytes, nthr
        type(mlx_custom_kernel_spec) :: spec
        spec%name               = 'forms_probe_tgmem'
        spec%source             = TGMEM_SOURCE
        spec%input_names        = [character(len=1) :: 'x']
        spec%output_names       = [character(len=3) :: 'out']
        spec%grid               = [nthr, 1, 1]
        spec%threadgroup        = [nthr, 1, 1]
        spec%output_shapes      = [nthr]
        spec%output_ranks       = [1]
        spec%output_dtypes      = [MLX_DTYPES%float32]
        spec%template_int_names = [character(len=2) :: 'NF']
        spec%template_ints      = [nbytes / 4]
    end function tgmem_probe_spec

    ! ---- the tail ----------------------------------------------------------------------------------------------

    ! T1: the current tail's inputs and outputs, one SIMD group of 32 lanes per pair, two pairs a threadgroup; a
    ! Metal form only (the current tail's CUDA source is not this form's)
    function tail_simd_spec( spec_t ) result(spec)
        type(polarft_tile_spec), intent(in) :: spec_t
        type(mlx_custom_kernel_spec) :: spec
        integer                      :: np
        spec             = tail_spec(spec_t, .false.)
        deallocate(spec%cuda_source)
        np               = spec_t%rt * spec_t%bt
        spec%name        = 'forms_tail_simd'
        spec%source      = T1_HEAD//T1_MIN//T1_DRAW
        spec%grid        = [32 * np, 1, 1]
        spec%threadgroup = [64, 1, 1]
    end function tail_simd_spec

    ! T2: the current tail's source with each compensated step replaced by a plain sum; ok is false when the
    ! current source does not hold exactly the two steps it is derived from; a Metal form only
    function tail_plain_spec( spec_t, ok ) result(spec)
        type(polarft_tile_spec), intent(in)  :: spec_t
        logical,                 intent(out) :: ok
        type(mlx_custom_kernel_spec)  :: spec
        character(len=:), allocatable :: src
        integer                       :: n, i
        spec = tail_spec(spec_t, .false.)
        deallocate(spec%cuda_source)
        src  = spec%source
        n    = 0
        do
            i = index(src, KAHAN_STEP)
            if( i == 0 ) exit
            src = src(1:i-1)//PLAIN_STEP//src(i+len(KAHAN_STEP):)
            n   = n + 1
        end do
        ok          = n == 2
        spec%name   = 'forms_tail_plain'
        spec%source = src
    end function tail_plain_spec

    ! ---- the reduction -----------------------------------------------------------------------------------------

    ! form 0 (serial), 1 (serial compensated) or 2 (threadgroup tree of tg threads) for ne evaluations of ns sums;
    ! inputs x (nt, ne) and y (ns, nt), output (ns, ne)
    function reduce_spec( form, ne, ns, tg ) result(spec)
        integer, intent(in) :: form, ne, ns, tg
        type(mlx_custom_kernel_spec) :: spec
        spec%input_names        = [character(len=1) :: 'x', 'y']
        spec%output_names       = [character(len=3) :: 'out']
        spec%output_shapes      = [ns, ne]
        spec%output_ranks       = [2]
        spec%output_dtypes      = [MLX_DTYPES%float32]
        spec%template_int_names = [character(len=3) :: 'NS', 'TG', 'NSG']
        spec%template_ints      = [ns, tg, tg / 32]
        spec%grid               = [ne, 1, 1]
        spec%threadgroup        = [min(ne, 64), 1, 1]
        select case( form )
            case( REDUCE_SERIAL )
                spec%name   = 'forms_reduce_serial'
                spec%source = R_HEAD//R0_BODY
            case( REDUCE_KAHAN )
                spec%name   = 'forms_reduce_kahan'
                spec%source = R_HEAD//R1_BODY
            case( REDUCE_TREE )
                spec%name        = 'forms_reduce_tree'
                spec%source      = R_HEAD//R2_PARTIALS//'threadgroup_barrier(mem_flags::mem_threadgroup);'//NL//R2_TOTAL
                spec%grid        = [ne * tg, 1, 1]
                spec%threadgroup = [tg, 1, 1]
        end select
    end function reduce_spec

    ! ---- sizes in an input -------------------------------------------------------------------------------------

    ! spec with its template integers read instead from an int32 input sz appended to the inputs: each template
    ! name becomes a constant of the body from sz in the templates' order; the source is otherwise unchanged; a Metal
    ! form only (a CUDA source of spec reads the templates)
    function sizes_in_input( spec ) result(s1)
        type(mlx_custom_kernel_spec), intent(in) :: spec
        type(mlx_custom_kernel_spec)  :: s1
        character(len=:), allocatable :: head
        character(len=16)             :: buf
        character(len=32)             :: names(size(spec%input_names) + 1)
        integer                       :: i
        s1   = spec
        head = ''
        do i = 1, size(spec%template_int_names)
            write(buf, '(i0)') i - 1
            head = head//'const int '//trim(spec%template_int_names(i))//' = sz['//trim(buf)//'];'//NL
        end do
        names(1:size(spec%input_names)) = spec%input_names
        names(size(names))              = 'sz'
        s1%input_names = names
        s1%name        = trim(spec%name)//'_sizes'
        s1%source      = head//spec%source
        if( allocated(s1%cuda_source) ) deallocate(s1%cuda_source)
        deallocate(s1%template_int_names, s1%template_ints)
    end function sizes_in_input

    ! ---- the selection -----------------------------------------------------------------------------------------

    ! E2 (simd false: one thread per particle) or E3 (one SIMD group per particle, threadgroups of 256) for the K
    ! best of npart columns; input t (nref, npart), outputs idx (int32) and val, (K, npart)
    function select_spec( simd, npart, k ) result(spec)
        logical, intent(in) :: simd
        integer, intent(in) :: npart, k
        type(mlx_custom_kernel_spec) :: spec
        spec%input_names        = [character(len=1) :: 't']
        spec%output_names       = [character(len=3) :: 'idx', 'val']
        spec%output_shapes      = [k, npart, k, npart]
        spec%output_ranks       = [2, 2]
        spec%output_dtypes      = [MLX_DTYPES%int32, MLX_DTYPES%float32]
        spec%template_int_names = [character(len=1) :: 'K']
        spec%template_ints      = [k]
        if( simd )then
            spec%name        = 'forms_select_simd'
            spec%source      = E3_SOURCE
            spec%grid        = [32 * npart, 1, 1]
            spec%threadgroup = [256, 1, 1]
        else
            spec%name        = 'forms_select_thread'
            spec%source      = E2_SOURCE
            spec%grid        = [npart, 1, 1]
            spec%threadgroup = [min(npart, 64), 1, 1]
        endif
    end function select_spec

    ! ---- the insertion probe ----------------------------------------------------------------------------------

    ! the kernel of a case for a batch of nb planes: atomic deposits, or the plain control
    function probe_spec( cs, nb, atomic ) result(spec)
        type(probe_case), intent(in) :: cs
        integer,          intent(in) :: nb
        logical,          intent(in) :: atomic
        type(mlx_custom_kernel_spec) :: spec
        integer                      :: nvox
        nvox = (cs%n / 2 + HALO_LOW + HALO + 1) * (cs%n + 2 * HALO + 1)**2
        spec%name = 'insert_plane_atomic'
        if( .not. atomic ) spec%name = 'insert_plane_plain'
        if( atomic )then
            spec%source = SRC_HEAD//SRC_ATOMIC//SRC_TAIL
        else
            spec%source = SRC_HEAD//SRC_PLAIN//SRC_TAIL
        endif
        spec%input_names        = [character(len=5) :: 'hk', 'rot', 'omega', 'c', 'q', 'coef']
        spec%output_names       = [character(len=4) :: 'num', 'dens']
        spec%grid               = [cs%npix, nb, 1]
        spec%threadgroup        = [min(256, cs%npix), 1, 1]
        spec%output_shapes      = [2, nvox, nvox]
        spec%output_ranks       = [2, 1]
        spec%output_dtypes      = [MLX_DTYPES%float32, MLX_DTYPES%float32]
        spec%init_value         = 0.
        spec%atomic_outputs     = atomic
        spec%template_int_names = [character(len=4) :: 'NPIX', 'HL', 'HK', 'NH', 'NK']
        spec%template_ints      = [cs%npix, HALO_LOW, cs%n / 2 + HALO, cs%n / 2 + HALO_LOW + HALO + 1, cs%n + 2 * HALO + 1]
    end function probe_spec

    ! the window's coefficients in single precision, (beta**2/4)**j / (j!)**2 in double precision rounded once, then
    ! 2/W and 1/W (the projector's, restated)
    function window_coefficients() result(c)
        real(real32) :: c(0:NCOEF+1)
        real(real64) :: beta, t
        real(real32) :: w
        integer      :: j
        w    = 2._real32 * KBWINSZ
        beta = PI * sqrt((real(w, real64)**2 / real(KBALPHA, real64)**2) * (real(KBALPHA, real64) - 0.5_real64)**2 - &
            &0.8_real64)
        t    = 1._real64
        do j = 0, NCOEF - 1
            c(j) = real(t, real32)
            t    = t * (beta**2 / 4._real64) / real((j + 1)**2, real64)
        end do
        c(NCOEF)   = 2._real32 / w
        c(NCOEF+1) = 1._real32 / w
    end function window_coefficients

end module mlxf_bench_kernel_forms_src
