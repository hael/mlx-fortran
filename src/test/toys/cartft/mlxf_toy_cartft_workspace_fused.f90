!@descr: the Cartesian calculator's fused kernels (test only): the pose evaluation and the polar sections' cut, each one custom kernel per launch, its source, spec and launch
! The kernel is the graph form's tile (mlxf_toy_cartft_workspace) in one launch: one threadgroup per entry, each thread
! over the pixels t, t + TG, ... with the graph's per-pixel arithmetic (MLX's precise cosine and sine; the correlation's
! model power in a first pass) and its sums in the graph's order, each thread's partial compensated (or plain),
! simd_sum within each SIMD group, the groups' sums through a threadgroup array, written as one partial per group or
! added by one thread in a fixed order. No two threads write one element and nothing is atomic: the result is
! repeatable. Inputs and outputs are MLX arrays. The kernel has a Metal and a CUDA source.
module mlxf_toy_cartft_workspace_fused
use, intrinsic :: iso_fortran_env, only: real32
use mlxf,                          only: mlx_array, mlx_custom_kernel, mlx_custom_kernel_spec, mlx_eval, mlx_to, &
                                         MLX_DTYPES
use mlxf_test_defs,                only: cartft_fused_launch
implicit none

public :: cartft_fused_spec, cartft_fused_evaluate, polar_cut_spec
private

character(len=1), parameter :: NL = achar(10)

! the entry, its slot, bank offset and rows; a thread's compensated partials; inputs bank (complex64, flat), obs
! (complex64, NPIX x slots), trv (float, NPIX x slots), tab (float, 4 x NPIX: h, k, multiplicity, shell), ent (float,
! 9 x n: 2 R(1,:), 2 R(2,:), shift, the observation's scale), sl (int32 0-based slots), rb (int32 bank offsets),
! cnt (int32, the entries), fs (float, 2 pi / box). Disabling contraction keeps the graph's separate multiply/add
! rounding in the gather.
character(len=*), parameter :: HEAD = &
    &'#pragma clang fp contract(off)'//NL// &
    &'threadgroup float shm[NSG * NS];'//NL// &
    &'const uint e = threadgroup_position_in_grid.x;'//NL// &
    &'const uint t = thread_position_in_threadgroup.x;'//NL// &
    &'const uint lane = thread_index_in_simdgroup;'//NL// &
    &'const uint sg = simdgroup_index_in_threadgroup;'//NL// &
    &'if (e >= uint(cnt[0])) return;'//NL// &
    &'const uint s0 = uint(sl[e]);'//NL// &
    &'const uint rbase = uint(rb[e]);'//NL// &
    &'const float r1[3] = {ent[9 * e], ent[9 * e + 1], ent[9 * e + 2]};'//NL// &
    &'const float r2[3] = {ent[9 * e + 3], ent[9 * e + 4], ent[9 * e + 5]};'//NL// &
    &'const float s1 = ent[9 * e + 6];'//NL// &
    &'const float s2 = ent[9 * e + 7];'//NL// &
    &'const float osc = ent[9 * e + 8];'//NL// &
    &'const float fsc = fs[0];'//NL// &
    &'float acc[NS];'//NL// &
    &'float cmp[NS];'//NL// &
    &'for (int q = 0; q < NS; ++q) { acc[q] = 0.0f; cmp[q] = 0.0f; }'//NL

! the correlation's first pass (residual form): the model M = phase transfer V over the pixels t, t + TG, ... (the
! pixel loop's arithmetic), the thread's |M|**2 times the multiplicity summed (compensated or plain), simd_sum per
! SIMD group, the groups' sums added in index order by one thread; every thread then takes the unit-norm model's
! scale msc = 1 / sqrt(|M|**2), rounded once
character(len=*), parameter :: POWER = &
    &'float msc = 0.0f;'//NL// &
    &'if (!EUCLID) {'//NL// &
    &'  float pa = 0.0f;'//NL// &
    &'  float pcm = 0.0f;'//NL// &
    &'  for (uint p = t; p < uint(NPIX); p += uint(TG)) {'//NL// &
    &'    const float hh = tab[4 * p];'//NL// &
    &'    const float kk = tab[4 * p + 1];'//NL// &
    &'    const float mult = tab[4 * p + 2];'//NL// &
    &'    float l[3]; float wt[3][3]; int nb[3];'//NL// &
    &'    for (int a = 0; a < 3; ++a) {'//NL// &
    &'      l[a] = hh * r1[a] + kk * r2[a];'//NL// &
    &'      const float mr = metal::rint(l[a]);'//NL// &
    &'      const float o = l[a] - mr;'//NL// &
    &'      const float om = o - 0.5f;'//NL// &
    &'      const float op = o + 0.5f;'//NL// &
    &'      wt[0][a] = om * om * 0.5f; wt[1][a] = 0.75f - o * o; wt[2][a] = op * op * 0.5f;'//NL// &
    &'      nb[a] = int(mr) + OFF;'//NL// &
    &'    }'//NL// &
    &'    const uint center = rbase + uint(nb[0]+1) + uint(EE)*(uint(nb[1]+1) + uint(EE)*uint(nb[2]+1));'//NL// &
    &'    const complex64_t anchor = bank[center];'//NL// &
    &'    float vr = 0.0f, vi = 0.0f;'//NL// &
    &'    for (int c = 0; c < 3; ++c) {'//NL// &
    &'      for (int b = 0; b < 3; ++b) {'//NL// &
    &'        for (int a = 0; a < 3; ++a) {'//NL// &
    &'          const uint pos = rbase + uint(nb[0] + a) + uint(EE) * (uint(nb[1] + b) + uint(EE) * uint(nb[2] + c));'// &
    &NL// &
    &'          const complex64_t g = bank[pos] - anchor;'//NL// &
    &'          const float w = wt[a][0] * wt[b][1] * wt[c][2];'//NL// &
    &'          vr += w * g.real; vi += w * g.imag;'//NL// &
    &'        }'//NL// &
    &'      }'//NL// &
    &'    }'//NL// &
    &'    vr += anchor.real; vi += anchor.imag;'//NL// &
    &'    const float arg = (hh * s1 + kk * s2) * fsc;'//NL// &
    &'    const float tr = trv[uint(NPIX) * s0 + p];'//NL// &
    &'    const float pc = metal::precise::cos(arg) * tr;'//NL// &
    &'    const float ps = metal::precise::sin(arg) * tr;'//NL// &
    &'    const float mr = pc * vr - ps * vi;'//NL// &
    &'    const float mi = pc * vi + ps * vr;'//NL// &
    &'    const float v = (mr * mr + mi * mi) * mult;'//NL// &
    &'    if (COMP) {'//NL// &
    &'      const float y = v - pcm;'//NL// &
    &'      const float z = pa + y;'//NL// &
    &'      pcm = (z - pa) - y;'//NL// &
    &'      pa = z;'//NL// &
    &'    } else {'//NL// &
    &'      pa += v;'//NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'  const float sp = simd_sum(pa);'//NL// &
    &'  if (lane == 0) shm[sg] = sp;'//NL// &
    &'  threadgroup_barrier(mem_flags::mem_threadgroup);'//NL// &
    &'  if (t == 0) {'//NL// &
    &'    float sum = 0.0f;'//NL// &
    &'    for (uint g = 0; g < uint(NSG); ++g) sum += shm[g];'//NL// &
    &'    shm[NSG] = sum;'//NL// &
    &'  }'//NL// &
    &'  threadgroup_barrier(mem_flags::mem_threadgroup);'//NL// &
    &'  msc = metal::precise::divide(1.0f, metal::precise::sqrt(shm[NSG]));'//NL// &
    &'  threadgroup_barrier(mem_flags::mem_threadgroup);'//NL// &
    &'}'//NL

! the pixel loop: coordinates, the stencil's weights and slopes, 27 gathered values, the model and its Jacobians
character(len=*), parameter :: PIXEL = &
    &'for (uint p = t; p < uint(NPIX); p += uint(TG)) {'//NL// &
    &'  const float hh = tab[4 * p];'//NL// &
    &'  const float kk = tab[4 * p + 1];'//NL// &
    &'  const float mult = tab[4 * p + 2];'//NL// &
    &'  float l[3]; float wt[3][3]; float dt[3][3]; int nb[3];'//NL// &
    &'  for (int a = 0; a < 3; ++a) {'//NL// &
    &'    l[a] = hh * r1[a] + kk * r2[a];'//NL// &
    &'    const float mr = metal::rint(l[a]);'//NL// &
    &'    const float o = l[a] - mr;'//NL// &
    &'    const float om = o - 0.5f;'//NL// &
    &'    const float op = o + 0.5f;'//NL// &
    &'    wt[0][a] = om * om * 0.5f; wt[1][a] = 0.75f - o * o; wt[2][a] = op * op * 0.5f;'//NL// &
    &'    dt[0][a] = om; dt[1][a] = o * (-2.0f); dt[2][a] = op;'//NL// &
    &'    nb[a] = int(mr) + OFF;'//NL// &
    &'  }'//NL// &
    &'  const uint center = rbase + uint(nb[0]+1) + uint(EE)*(uint(nb[1]+1) + uint(EE)*uint(nb[2]+1));'//NL// &
    &'  const complex64_t anchor = bank[center];'//NL// &
    &'  float vr = 0.0f, vi = 0.0f, dr[3] = {0.0f, 0.0f, 0.0f}, di[3] = {0.0f, 0.0f, 0.0f};'//NL// &
    &'  for (int c = 0; c < 3; ++c) {'//NL// &
    &'    for (int b = 0; b < 3; ++b) {'//NL// &
    &'      for (int a = 0; a < 3; ++a) {'//NL// &
    &'        const uint pos = rbase + uint(nb[0] + a) + uint(EE) * (uint(nb[1] + b) + uint(EE) * uint(nb[2] + c));'// &
    &NL// &
    &'        const complex64_t g = bank[pos] - anchor;'//NL// &
    &'        const float w = wt[a][0] * wt[b][1] * wt[c][2];'//NL// &
    &'        const float w1 = dt[a][0] * wt[b][1] * wt[c][2];'//NL// &
    &'        const float w2 = wt[a][0] * dt[b][1] * wt[c][2];'//NL// &
    &'        const float w3 = wt[a][0] * wt[b][1] * dt[c][2];'//NL// &
    &'        vr += w * g.real; vi += w * g.imag;'//NL// &
    &'        dr[0] += w1 * g.real; di[0] += w1 * g.imag;'//NL// &
    &'        dr[1] += w2 * g.real; di[1] += w2 * g.imag;'//NL// &
    &'        dr[2] += w3 * g.real; di[2] += w3 * g.imag;'//NL// &
    &'      }'//NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'  vr += anchor.real; vi += anchor.imag;'//NL// &
    &'  const float arg = (hh * s1 + kk * s2) * fsc;'//NL// &
    &'  const float tr = trv[uint(NPIX) * s0 + p];'//NL// &
    &'  const complex64_t xo = obs[uint(NPIX) * s0 + p];'//NL// &
    &'  const float pc = metal::precise::cos(arg) * tr;'//NL// &
    &'  const float ps = metal::precise::sin(arg) * tr;'//NL// &
    &'  const float xr = xo.real;'//NL// &
    &'  const float xi = xo.imag;'//NL// &
    &'  const float mr = pc * vr - ps * vi;'//NL// &
    &'  const float mi = pc * vi + ps * vr;'//NL// &
    &'  float jr[3], ji[3], u[3];'//NL// &
    &'  for (int a = 0; a < 3; ++a) {'//NL// &
    &'    const int b = (a + 1) % 3;'//NL// &
    &'    const int i = (a + 2) % 3;'//NL// &
    &'    const float cr = dr[b] * l[i] - dr[i] * l[b];'//NL// &
    &'    const float ci = di[b] * l[i] - di[i] * l[b];'//NL// &
    &'    jr[a] = pc * cr - ps * ci;'//NL// &
    &'    ji[a] = pc * ci + ps * cr;'//NL// &
    &'  }'//NL// &
    &'  const float fh = hh * fsc;'//NL// &
    &'  const float fk = kk * fsc;'//NL// &
    &'  const float fw = fh * fh + fk * fk;'//NL// &
    &'  const float m2 = mr * mr + mi * mi;'//NL// &
    &'  const float xmr = xr * mr + xi * mi;'//NL// &
    &'  const float q = xr * mi - xi * mr;'//NL// &
    &'  for (int a = 0; a < 3; ++a) u[a] = jr[a] * mi - ji[a] * mr;'//NL// &
    &'  float hes[15];'//NL// &
    &'  int n = 0;'//NL// &
    &'  for (int a = 0; a < 3; ++a) {'//NL// &
    &'    for (int b = a; b < 3; ++b) { hes[n] = jr[a] * jr[b] + ji[a] * ji[b]; ++n; }'//NL// &
    &'    hes[n] = (fh * u[a]) * (-1.0f); ++n;'//NL// &
    &'    hes[n] = (fk * u[a]) * (-1.0f); ++n;'//NL// &
    &'  }'//NL// &
    &'  hes[12] = fh * fh * m2; hes[13] = fh * fk * m2; hes[14] = fk * fk * m2;'//NL// &
    &'  float qs[NS];'//NL// &
    &'  if (EUCLID) {'//NL// &
    &'    const float rr = mr - xr;'//NL// &
    &'    const float ri = mi - xi;'//NL// &
    &'    qs[0] = rr * rr + ri * ri;'//NL// &
    &'    for (int a = 0; a < 3; ++a) qs[1 + a] = jr[a] * rr + ji[a] * ri;'//NL// &
    &'    qs[4] = fh * q; qs[5] = fk * q;'//NL// &
    &'    for (int j = 0; j < 15; ++j) qs[6 + j] = hes[j];'//NL// &
    &'    qs[21] = fw * m2; qs[22] = fw * xmr;'//NL// &
    &'  } else {'//NL// &
    &'    const float nr = msc * mr;'//NL// &
    &'    const float ni = msc * mi;'//NL// &
    &'    const float rr = nr - osc * xr;'//NL// &
    &'    const float ri = ni - osc * xi;'//NL// &
    &'    const float qr = rr * mi - ri * mr;'//NL// &
    &'    qs[0] = rr * rr + ri * ri;'//NL// &
    &'    for (int a = 0; a < 3; ++a) { qs[1 + a] = jr[a] * rr + ji[a] * ri; qs[6 + a] = jr[a] * nr + ji[a] * ni; }'//NL// &
    &'    qs[4] = (fh * qr) * (-1.0f); qs[5] = (fk * qr) * (-1.0f);'//NL// &
    &'    for (int j = 0; j < 15; ++j) qs[9 + j] = hes[j];'//NL// &
    &'    qs[24] = fw * m2; qs[25] = fw * xmr; qs[26] = rr * nr + ri * ni; qs[27] = m2;'//NL// &
    &'    qs[28] = (p == 0u) ? msc : 0.0f;'//NL// &
    &'  }'//NL// &
    &'  for (int j = 0; j < NS; ++j) {'//NL// &
    &'    const float v = (!EUCLID && j == NS - 1) ? qs[j] : qs[j] * mult;'//NL// &
    &'    if (COMP) {'//NL// &
    &'      const float y = v - cmp[j];'//NL// &
    &'      const float z = acc[j] + y;'//NL// &
    &'      cmp[j] = (z - acc[j]) - y;'//NL// &
    &'      acc[j] = z;'//NL// &
    &'    } else {'//NL// &
    &'      acc[j] += v;'//NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'}'//NL

! the tree: simd_sum per SIMD group into the threadgroup array; after the barrier one thread writes the SIMD groups'
! sums (PART = NSG) or adds them in index order (PART = 1)
character(len=*), parameter :: TREE = &
    &'for (int j = 0; j < NS; ++j) {'//NL// &
    &'  const float v = simd_sum(acc[j]);'//NL// &
    &'  if (lane == 0) shm[sg * uint(NS) + uint(j)] = v;'//NL// &
    &'}'//NL// &
    &'threadgroup_barrier(mem_flags::mem_threadgroup);'//NL// &
    &'if (t == 0) {'//NL// &
    &'  for (int j = 0; j < NS; ++j) {'//NL// &
    &'    if (PART == 1) {'//NL// &
    &'      float s = 0.0f;'//NL// &
    &'      for (uint g = 0; g < uint(NSG); ++g) s += shm[g * uint(NS) + uint(j)];'//NL// &
    &'      part[e * uint(NS) + uint(j)] = s;'//NL// &
    &'    } else {'//NL// &
    &'      for (uint g = 0; g < uint(NSG); ++g) part[(e * uint(NSG) + g) * uint(NS) + uint(j)] = shm[g * uint(NS) + uint(j)];'// &
    &NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'}'

! the same kernel for MLX's CUDA backend: a block per entry, the SIMD groups warps of 32 (the threadgroup a multiple
! of 32), shared memory and __syncthreads for the threadgroup array and barrier, each warp's sums reduced to its
! lane 0 by a shuffle tree; unsigned int for uint, rintf, cosf and sinf (MLX compiles without fast math) and
! complex64_t's real() and imag(); the early return is the whole block's, as on Metal. NVRTC contracts a multiply
! into the add or subtract it feeds and MLX passes no option against it: each such multiply is __fmul_rn, which
! is never merged, so the kernel rounds every multiply and add separately, as the graph does
character(len=*), parameter :: CUDA_HEAD = &
    &'typedef unsigned int uint;'//NL// &
    &'__shared__ float shm[NSG * NS];'//NL// &
    &'const uint e = blockIdx.x;'//NL// &
    &'const uint t = threadIdx.x;'//NL// &
    &'const uint lane = threadIdx.x % 32;'//NL// &
    &'const uint sg = threadIdx.x / 32;'//NL// &
    &'if (e >= uint(cnt[0])) return;'//NL// &
    &'const uint s0 = uint(sl[e]);'//NL// &
    &'const uint rbase = uint(rb[e]);'//NL// &
    &'const float r1[3] = {ent[9 * e], ent[9 * e + 1], ent[9 * e + 2]};'//NL// &
    &'const float r2[3] = {ent[9 * e + 3], ent[9 * e + 4], ent[9 * e + 5]};'//NL// &
    &'const float s1 = ent[9 * e + 6];'//NL// &
    &'const float s2 = ent[9 * e + 7];'//NL// &
    &'const float osc = ent[9 * e + 8];'//NL// &
    &'const float fsc = fs[0];'//NL// &
    &'float acc[NS];'//NL// &
    &'float cmp[NS];'//NL// &
    &'for (int q = 0; q < NS; ++q) { acc[q] = 0.0f; cmp[q] = 0.0f; }'//NL

! the correlation's first pass for MLX's CUDA backend (see the pose kernel's note): each warp's sum by the shuffle
! tree, __syncthreads for the barriers, sqrtf and the division correctly rounded (MLX compiles without fast math)
character(len=*), parameter :: CUDA_POWER = &
    &'float msc = 0.0f;'//NL// &
    &'if (!EUCLID) {'//NL// &
    &'  float pa = 0.0f;'//NL// &
    &'  float pcm = 0.0f;'//NL// &
    &'  for (uint p = t; p < uint(NPIX); p += uint(TG)) {'//NL// &
    &'    const float hh = tab[4 * p];'//NL// &
    &'    const float kk = tab[4 * p + 1];'//NL// &
    &'    const float mult = tab[4 * p + 2];'//NL// &
    &'    float l[3]; float wt[3][3]; int nb[3];'//NL// &
    &'    for (int a = 0; a < 3; ++a) {'//NL// &
    &'      l[a] = __fmul_rn(hh, r1[a]) + __fmul_rn(kk, r2[a]);'//NL// &
    &'      const float mr = rintf(l[a]);'//NL// &
    &'      const float o = l[a] - mr;'//NL// &
    &'      const float om = o - 0.5f;'//NL// &
    &'      const float op = o + 0.5f;'//NL// &
    &'      wt[0][a] = om * om * 0.5f; wt[1][a] = 0.75f - __fmul_rn(o, o); wt[2][a] = op * op * 0.5f;'//NL// &
    &'      nb[a] = int(mr) + OFF;'//NL// &
    &'    }'//NL// &
    &'    const uint center = rbase + uint(nb[0]+1) + uint(EE)*(uint(nb[1]+1) + uint(EE)*uint(nb[2]+1));'//NL// &
    &'    const complex64_t anchor = bank[center];'//NL// &
    &'    float vr = 0.0f, vi = 0.0f;'//NL// &
    &'    for (int c = 0; c < 3; ++c) {'//NL// &
    &'      for (int b = 0; b < 3; ++b) {'//NL// &
    &'        for (int a = 0; a < 3; ++a) {'//NL// &
    &'          const uint pos = rbase + uint(nb[0] + a) + uint(EE) * (uint(nb[1] + b) + uint(EE) * uint(nb[2] + c));'// &
    &NL// &
    &'          const complex64_t g = bank[pos] - anchor;'//NL// &
    &'          const float w = wt[a][0] * wt[b][1] * wt[c][2];'//NL// &
    &'          vr += __fmul_rn(w, g.real()); vi += __fmul_rn(w, g.imag());'//NL// &
    &'        }'//NL// &
    &'      }'//NL// &
    &'    }'//NL// &
    &'    vr += anchor.real(); vi += anchor.imag();'//NL// &
    &'    const float arg = (__fmul_rn(hh, s1) + __fmul_rn(kk, s2)) * fsc;'//NL// &
    &'    const float tr = trv[uint(NPIX) * s0 + p];'//NL// &
    &'    const float pc = cosf(arg) * tr;'//NL// &
    &'    const float ps = sinf(arg) * tr;'//NL// &
    &'    const float mr = __fmul_rn(pc, vr) - __fmul_rn(ps, vi);'//NL// &
    &'    const float mi = __fmul_rn(pc, vi) + __fmul_rn(ps, vr);'//NL// &
    &'    const float v = __fmul_rn(__fmul_rn(mr, mr) + __fmul_rn(mi, mi), mult);'//NL// &
    &'    if (COMP) {'//NL// &
    &'      const float y = v - pcm;'//NL// &
    &'      const float z = pa + y;'//NL// &
    &'      pcm = (z - pa) - y;'//NL// &
    &'      pa = z;'//NL// &
    &'    } else {'//NL// &
    &'      pa += v;'//NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'  float sp = pa;'//NL// &
    &'  for (int sh = 16; sh > 0; sh /= 2) sp += __shfl_down_sync(0xffffffffu, sp, sh);'//NL// &
    &'  if (lane == 0) shm[sg] = sp;'//NL// &
    &'  __syncthreads();'//NL// &
    &'  if (t == 0) {'//NL// &
    &'    float sum = 0.0f;'//NL// &
    &'    for (uint g = 0; g < uint(NSG); ++g) sum += shm[g];'//NL// &
    &'    shm[NSG] = sum;'//NL// &
    &'  }'//NL// &
    &'  __syncthreads();'//NL// &
    &'  msc = 1.0f / sqrtf(shm[NSG]);'//NL// &
    &'  __syncthreads();'//NL// &
    &'}'//NL

character(len=*), parameter :: CUDA_PIXEL = &
    &'for (uint p = t; p < uint(NPIX); p += uint(TG)) {'//NL// &
    &'  const float hh = tab[4 * p];'//NL// &
    &'  const float kk = tab[4 * p + 1];'//NL// &
    &'  const float mult = tab[4 * p + 2];'//NL// &
    &'  float l[3]; float wt[3][3]; float dt[3][3]; int nb[3];'//NL// &
    &'  for (int a = 0; a < 3; ++a) {'//NL// &
    &'    l[a] = __fmul_rn(hh, r1[a]) + __fmul_rn(kk, r2[a]);'//NL// &
    &'    const float mr = rintf(l[a]);'//NL// &
    &'    const float o = l[a] - mr;'//NL// &
    &'    const float om = o - 0.5f;'//NL// &
    &'    const float op = o + 0.5f;'//NL// &
    &'    wt[0][a] = om * om * 0.5f; wt[1][a] = 0.75f - __fmul_rn(o, o); wt[2][a] = op * op * 0.5f;'//NL// &
    &'    dt[0][a] = om; dt[1][a] = o * (-2.0f); dt[2][a] = op;'//NL// &
    &'    nb[a] = int(mr) + OFF;'//NL// &
    &'  }'//NL// &
    &'  const uint center = rbase + uint(nb[0]+1) + uint(EE)*(uint(nb[1]+1) + uint(EE)*uint(nb[2]+1));'//NL// &
    &'  const complex64_t anchor = bank[center];'//NL// &
    &'  float vr = 0.0f, vi = 0.0f, dr[3] = {0.0f, 0.0f, 0.0f}, di[3] = {0.0f, 0.0f, 0.0f};'//NL// &
    &'  for (int c = 0; c < 3; ++c) {'//NL// &
    &'    for (int b = 0; b < 3; ++b) {'//NL// &
    &'      for (int a = 0; a < 3; ++a) {'//NL// &
    &'        const uint pos = rbase + uint(nb[0] + a) + uint(EE) * (uint(nb[1] + b) + uint(EE) * uint(nb[2] + c));'// &
    &NL// &
    &'        const complex64_t g = bank[pos] - anchor;'//NL// &
    &'        const float w = wt[a][0] * wt[b][1] * wt[c][2];'//NL// &
    &'        const float w1 = dt[a][0] * wt[b][1] * wt[c][2];'//NL// &
    &'        const float w2 = wt[a][0] * dt[b][1] * wt[c][2];'//NL// &
    &'        const float w3 = wt[a][0] * wt[b][1] * dt[c][2];'//NL// &
    &'        vr += __fmul_rn(w, g.real()); vi += __fmul_rn(w, g.imag());'//NL// &
    &'        dr[0] += __fmul_rn(w1, g.real()); di[0] += __fmul_rn(w1, g.imag());'//NL// &
    &'        dr[1] += __fmul_rn(w2, g.real()); di[1] += __fmul_rn(w2, g.imag());'//NL// &
    &'        dr[2] += __fmul_rn(w3, g.real()); di[2] += __fmul_rn(w3, g.imag());'//NL// &
    &'      }'//NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'  vr += anchor.real(); vi += anchor.imag();'//NL// &
    &'  const float arg = (__fmul_rn(hh, s1) + __fmul_rn(kk, s2)) * fsc;'//NL// &
    &'  const float tr = trv[uint(NPIX) * s0 + p];'//NL// &
    &'  const complex64_t xo = obs[uint(NPIX) * s0 + p];'//NL// &
    &'  const float pc = cosf(arg) * tr;'//NL// &
    &'  const float ps = sinf(arg) * tr;'//NL// &
    &'  const float xr = xo.real();'//NL// &
    &'  const float xi = xo.imag();'//NL// &
    &'  const float mr = __fmul_rn(pc, vr) - __fmul_rn(ps, vi);'//NL// &
    &'  const float mi = __fmul_rn(pc, vi) + __fmul_rn(ps, vr);'//NL// &
    &'  float jr[3], ji[3], u[3];'//NL// &
    &'  for (int a = 0; a < 3; ++a) {'//NL// &
    &'    const int b = (a + 1) % 3;'//NL// &
    &'    const int i = (a + 2) % 3;'//NL// &
    &'    const float cr = __fmul_rn(dr[b], l[i]) - __fmul_rn(dr[i], l[b]);'//NL// &
    &'    const float ci = __fmul_rn(di[b], l[i]) - __fmul_rn(di[i], l[b]);'//NL// &
    &'    jr[a] = __fmul_rn(pc, cr) - __fmul_rn(ps, ci);'//NL// &
    &'    ji[a] = __fmul_rn(pc, ci) + __fmul_rn(ps, cr);'//NL// &
    &'  }'//NL// &
    &'  const float fh = hh * fsc;'//NL// &
    &'  const float fk = kk * fsc;'//NL// &
    &'  const float fw = __fmul_rn(fh, fh) + __fmul_rn(fk, fk);'//NL// &
    &'  const float m2 = __fmul_rn(mr, mr) + __fmul_rn(mi, mi);'//NL// &
    &'  const float xmr = __fmul_rn(xr, mr) + __fmul_rn(xi, mi);'//NL// &
    &'  const float q = __fmul_rn(xr, mi) - __fmul_rn(xi, mr);'//NL// &
    &'  for (int a = 0; a < 3; ++a) u[a] = __fmul_rn(jr[a], mi) - __fmul_rn(ji[a], mr);'//NL// &
    &'  float hes[15];'//NL// &
    &'  int n = 0;'//NL// &
    &'  for (int a = 0; a < 3; ++a) {'//NL// &
    &'    for (int b = a; b < 3; ++b) { hes[n] = __fmul_rn(jr[a], jr[b]) + __fmul_rn(ji[a], ji[b]); ++n; }'//NL// &
    &'    hes[n] = (fh * u[a]) * (-1.0f); ++n;'//NL// &
    &'    hes[n] = (fk * u[a]) * (-1.0f); ++n;'//NL// &
    &'  }'//NL// &
    &'  hes[12] = fh * fh * m2; hes[13] = fh * fk * m2; hes[14] = fk * fk * m2;'//NL// &
    &'  float qs[NS];'//NL// &
    &'  if (EUCLID) {'//NL// &
    &'    const float rr = mr - xr;'//NL// &
    &'    const float ri = mi - xi;'//NL// &
    &'    qs[0] = __fmul_rn(rr, rr) + __fmul_rn(ri, ri);'//NL// &
    &'    for (int a = 0; a < 3; ++a) qs[1 + a] = __fmul_rn(jr[a], rr) + __fmul_rn(ji[a], ri);'//NL// &
    &'    qs[4] = fh * q; qs[5] = fk * q;'//NL// &
    &'    for (int j = 0; j < 15; ++j) qs[6 + j] = hes[j];'//NL// &
    &'    qs[21] = fw * m2; qs[22] = fw * xmr;'//NL// &
    &'  } else {'//NL// &
    &'    const float nr = msc * mr;'//NL// &
    &'    const float ni = msc * mi;'//NL// &
    &'    const float rr = __fmul_rn(msc, mr) - __fmul_rn(osc, xr);'//NL// &
    &'    const float ri = __fmul_rn(msc, mi) - __fmul_rn(osc, xi);'//NL// &
    &'    const float qr = __fmul_rn(rr, mi) - __fmul_rn(ri, mr);'//NL// &
    &'    qs[0] = __fmul_rn(rr, rr) + __fmul_rn(ri, ri);'//NL// &
    &'    for (int a = 0; a < 3; ++a) {'//NL// &
    &'      qs[1 + a] = __fmul_rn(jr[a], rr) + __fmul_rn(ji[a], ri);'//NL// &
    &'      qs[6 + a] = __fmul_rn(jr[a], nr) + __fmul_rn(ji[a], ni);'//NL// &
    &'    }'//NL// &
    &'    qs[4] = (fh * qr) * (-1.0f); qs[5] = (fk * qr) * (-1.0f);'//NL// &
    &'    for (int j = 0; j < 15; ++j) qs[9 + j] = hes[j];'//NL// &
    &'    qs[24] = fw * m2; qs[25] = fw * xmr; qs[26] = __fmul_rn(rr, nr) + __fmul_rn(ri, ni); qs[27] = m2;'//NL// &
    &'    qs[28] = (p == 0u) ? msc : 0.0f;'//NL// &
    &'  }'//NL// &
    &'  for (int j = 0; j < NS; ++j) {'//NL// &
    &'    const float v = (!EUCLID && j == NS - 1) ? qs[j] : __fmul_rn(qs[j], mult);'//NL// &
    &'    if (COMP) {'//NL// &
    &'      const float y = v - cmp[j];'//NL// &
    &'      const float z = acc[j] + y;'//NL// &
    &'      cmp[j] = (z - acc[j]) - y;'//NL// &
    &'      acc[j] = z;'//NL// &
    &'    } else {'//NL// &
    &'      acc[j] += v;'//NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'}'//NL

character(len=*), parameter :: CUDA_TREE = &
    &'for (int j = 0; j < NS; ++j) {'//NL// &
    &'  float v = acc[j];'//NL// &
    &'  for (int sh = 16; sh > 0; sh /= 2) v += __shfl_down_sync(0xffffffffu, v, sh);'//NL// &
    &'  if (lane == 0) shm[sg * uint(NS) + uint(j)] = v;'//NL// &
    &'}'//NL// &
    &'__syncthreads();'//NL// &
    &'if (t == 0) {'//NL// &
    &'  for (int j = 0; j < NS; ++j) {'//NL// &
    &'    if (PART == 1) {'//NL// &
    &'      float s = 0.0f;'//NL// &
    &'      for (uint g = 0; g < uint(NSG); ++g) s += shm[g * uint(NS) + uint(j)];'//NL// &
    &'      part[e * uint(NS) + uint(j)] = s;'//NL// &
    &'    } else {'//NL// &
    &'      for (uint g = 0; g < uint(NSG); ++g) part[(e * uint(NSG) + g) * uint(NS) + uint(j)] = shm[g * uint(NS) + uint(j)];'// &
    &NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'}'

! the polar cut (one threadgroup per entry, its threads over the section's samples, no reduction): inputs bank (complex64,
! flat), rows (float, 15 x n: the frame by rows, then the two tilt directions), rb (int32 bank offsets), qx and qy
! (float, the samples' positions), pf (float, the padding factor), cnt (int32, the entries); outputs the section and
! its two tilt derivatives (complex64, NS x n). The positions are the frame's two rows combined with the sample's
! coordinates and padded; the stencil is the pose kernel's; the gradient is padded back and turned by the frame
character(len=*), parameter :: CUT_HEAD = &
    &'#pragma clang fp contract(off)'//NL// &
    &'const uint e = threadgroup_position_in_grid.x;'//NL// &
    &'const uint t = thread_position_in_threadgroup.x;'//NL// &
    &'if (e >= uint(cnt[0])) return;'//NL// &
    &'const uint rbase = uint(rb[e]);'//NL// &
    &'float f[3][3];'//NL// &
    &'float vs[3][2];'//NL// &
    &'for (int a = 0; a < 3; ++a) {'//NL// &
    &'  for (int c = 0; c < 3; ++c) f[a][c] = rows[15 * e + 3 * a + c];'//NL// &
    &'  for (int b = 0; b < 2; ++b) vs[a][b] = rows[15 * e + 9 + 3 * b + a];'//NL// &
    &'}'//NL// &
    &'const float pf = padf[0];'//NL

character(len=*), parameter :: CUT_SAMPLE = &
    &'for (uint s = t; s < uint(NS); s += uint(TG)) {'//NL// &
    &'  const float q1 = qx[s];'//NL// &
    &'  const float q2 = qy[s];'//NL// &
    &'  float l[3]; float wt[3][3]; float dt[3][3]; int nb[3];'//NL// &
    &'  for (int a = 0; a < 3; ++a) {'//NL// &
    &'    const float lo = q1 * f[0][a] + q2 * f[1][a];'//NL// &
    &'    l[a] = lo * pf;'//NL// &
    &'    const float mr = metal::rint(l[a]);'//NL// &
    &'    const float o = l[a] - mr;'//NL// &
    &'    const float om = o - 0.5f;'//NL// &
    &'    const float op = o + 0.5f;'//NL// &
    &'    wt[0][a] = om * om * 0.5f; wt[1][a] = 0.75f - o * o; wt[2][a] = op * op * 0.5f;'//NL// &
    &'    dt[0][a] = om; dt[1][a] = o * (-2.0f); dt[2][a] = op;'//NL// &
    &'    nb[a] = int(mr) + OFF;'//NL// &
    &'  }'//NL// &
    &'  float vr = 0.0f, vi = 0.0f, dr[3] = {0.0f, 0.0f, 0.0f}, di[3] = {0.0f, 0.0f, 0.0f};'//NL// &
    &'  for (int c = 0; c < 3; ++c) {'//NL// &
    &'    for (int b = 0; b < 3; ++b) {'//NL// &
    &'      for (int a = 0; a < 3; ++a) {'//NL// &
    &'        const uint pos = rbase + uint(nb[0] + a) + uint(EE) * (uint(nb[1] + b) + uint(EE) * uint(nb[2] + c));'// &
    &NL// &
    &'        const complex64_t g = bank[pos];'//NL// &
    &'        const float w = wt[a][0] * wt[b][1] * wt[c][2];'//NL// &
    &'        const float w1 = dt[a][0] * wt[b][1] * wt[c][2];'//NL// &
    &'        const float w2 = wt[a][0] * dt[b][1] * wt[c][2];'//NL// &
    &'        const float w3 = wt[a][0] * wt[b][1] * dt[c][2];'//NL// &
    &'        vr += w * g.real; vi += w * g.imag;'//NL// &
    &'        dr[0] += w1 * g.real; di[0] += w1 * g.imag;'//NL// &
    &'        dr[1] += w2 * g.real; di[1] += w2 * g.imag;'//NL// &
    &'        dr[2] += w3 * g.real; di[2] += w3 * g.imag;'//NL// &
    &'      }'//NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'  float gr[3], gi[3], gsr[3], gsi[3];'//NL// &
    &'  for (int c = 0; c < 3; ++c) { gr[c] = dr[c] * pf; gi[c] = di[c] * pf; }'//NL// &
    &'  for (int a = 0; a < 3; ++a) {'//NL// &
    &'    gsr[a] = f[a][0] * gr[0] + f[a][1] * gr[1] + f[a][2] * gr[2];'//NL// &
    &'    gsi[a] = f[a][0] * gi[0] + f[a][1] * gi[1] + f[a][2] * gi[2];'//NL// &
    &'  }'//NL// &
    &'  const uint o0 = e * uint(NS) + s;'//NL// &
    &'  sect[o0] = complex64_t(vr, vi);'//NL// &
    &'  for (int b = 0; b < 2; ++b) {'//NL// &
    &'    const float u1 = q1 * gsr[1] - q2 * gsr[0];'//NL// &
    &'    const float u2 = q1 * gsi[1] - q2 * gsi[0];'//NL// &
    &'    const float u3 = vs[0][b] * q2 - vs[1][b] * q1;'//NL// &
    &'    const float dre = -(vs[2][b] * u1 + u3 * gsr[2]);'//NL// &
    &'    const float dim = -(vs[2][b] * u2 + u3 * gsi[2]);'//NL// &
    &'    if (b == 0) d1[o0] = complex64_t(dre, dim); else d2[o0] = complex64_t(dre, dim);'//NL// &
    &'  }'//NL// &
    &'}'

! the same for MLX's CUDA backend (see the pose kernel's note): every multiply that feeds an add or a subtract is
! __fmul_rn, which NVRTC never merges
character(len=*), parameter :: CUT_CUDA_HEAD = &
    &'typedef unsigned int uint;'//NL// &
    &'const uint e = blockIdx.x;'//NL// &
    &'const uint t = threadIdx.x;'//NL// &
    &'if (e >= uint(cnt[0])) return;'//NL// &
    &'const uint rbase = uint(rb[e]);'//NL// &
    &'float f[3][3];'//NL// &
    &'float vs[3][2];'//NL// &
    &'for (int a = 0; a < 3; ++a) {'//NL// &
    &'  for (int c = 0; c < 3; ++c) f[a][c] = rows[15 * e + 3 * a + c];'//NL// &
    &'  for (int b = 0; b < 2; ++b) vs[a][b] = rows[15 * e + 9 + 3 * b + a];'//NL// &
    &'}'//NL// &
    &'const float pf = padf[0];'//NL

character(len=*), parameter :: CUT_CUDA_SAMPLE = &
    &'for (uint s = t; s < uint(NS); s += uint(TG)) {'//NL// &
    &'  const float q1 = qx[s];'//NL// &
    &'  const float q2 = qy[s];'//NL// &
    &'  float l[3]; float wt[3][3]; float dt[3][3]; int nb[3];'//NL// &
    &'  for (int a = 0; a < 3; ++a) {'//NL// &
    &'    const float lo = __fmul_rn(q1, f[0][a]) + __fmul_rn(q2, f[1][a]);'//NL// &
    &'    l[a] = lo * pf;'//NL// &
    &'    const float mr = rintf(l[a]);'//NL// &
    &'    const float o = l[a] - mr;'//NL// &
    &'    const float om = o - 0.5f;'//NL// &
    &'    const float op = o + 0.5f;'//NL// &
    &'    wt[0][a] = om * om * 0.5f; wt[1][a] = 0.75f - __fmul_rn(o, o); wt[2][a] = op * op * 0.5f;'//NL// &
    &'    dt[0][a] = om; dt[1][a] = o * (-2.0f); dt[2][a] = op;'//NL// &
    &'    nb[a] = int(mr) + OFF;'//NL// &
    &'  }'//NL// &
    &'  float vr = 0.0f, vi = 0.0f, dr[3] = {0.0f, 0.0f, 0.0f}, di[3] = {0.0f, 0.0f, 0.0f};'//NL// &
    &'  for (int c = 0; c < 3; ++c) {'//NL// &
    &'    for (int b = 0; b < 3; ++b) {'//NL// &
    &'      for (int a = 0; a < 3; ++a) {'//NL// &
    &'        const uint pos = rbase + uint(nb[0] + a) + uint(EE) * (uint(nb[1] + b) + uint(EE) * uint(nb[2] + c));'// &
    &NL// &
    &'        const complex64_t g = bank[pos];'//NL// &
    &'        const float w = wt[a][0] * wt[b][1] * wt[c][2];'//NL// &
    &'        const float w1 = dt[a][0] * wt[b][1] * wt[c][2];'//NL// &
    &'        const float w2 = wt[a][0] * dt[b][1] * wt[c][2];'//NL// &
    &'        const float w3 = wt[a][0] * wt[b][1] * dt[c][2];'//NL// &
    &'        vr += __fmul_rn(w, g.real()); vi += __fmul_rn(w, g.imag());'//NL// &
    &'        dr[0] += __fmul_rn(w1, g.real()); di[0] += __fmul_rn(w1, g.imag());'//NL// &
    &'        dr[1] += __fmul_rn(w2, g.real()); di[1] += __fmul_rn(w2, g.imag());'//NL// &
    &'        dr[2] += __fmul_rn(w3, g.real()); di[2] += __fmul_rn(w3, g.imag());'//NL// &
    &'      }'//NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'  float gr[3], gi[3], gsr[3], gsi[3];'//NL// &
    &'  for (int c = 0; c < 3; ++c) { gr[c] = dr[c] * pf; gi[c] = di[c] * pf; }'//NL// &
    &'  for (int a = 0; a < 3; ++a) {'//NL// &
    &'    gsr[a] = __fmul_rn(f[a][0], gr[0]) + __fmul_rn(f[a][1], gr[1]) + __fmul_rn(f[a][2], gr[2]);'//NL// &
    &'    gsi[a] = __fmul_rn(f[a][0], gi[0]) + __fmul_rn(f[a][1], gi[1]) + __fmul_rn(f[a][2], gi[2]);'//NL// &
    &'  }'//NL// &
    &'  const uint o0 = e * uint(NS) + s;'//NL// &
    &'  sect[o0] = complex64_t(vr, vi);'//NL// &
    &'  for (int b = 0; b < 2; ++b) {'//NL// &
    &'    const float u1 = __fmul_rn(q1, gsr[1]) - __fmul_rn(q2, gsr[0]);'//NL// &
    &'    const float u2 = __fmul_rn(q1, gsi[1]) - __fmul_rn(q2, gsi[0]);'//NL// &
    &'    const float u3 = __fmul_rn(vs[0][b], q2) - __fmul_rn(vs[1][b], q1);'//NL// &
    &'    const float dre = -(__fmul_rn(vs[2][b], u1) + __fmul_rn(u3, gsr[2]));'//NL// &
    &'    const float dim = -(__fmul_rn(vs[2][b], u2) + __fmul_rn(u3, gsi[2]));'//NL// &
    &'    if (b == 0) d1[o0] = complex64_t(dre, dim); else d2[o0] = complex64_t(dre, dim);'//NL// &
    &'  }'//NL// &
    &'}'

contains

    ! the kernel of one launch: grid of tg threads per entry of the rounded count, threadgroups of tg; the output the
    ! partials (nsum, partials, nq)
    function cartft_fused_spec( launch ) result(spec)
        type(cartft_fused_launch), intent(in) :: launch
        type(mlx_custom_kernel_spec) :: spec
        integer                      :: ic, ie
        ic = 0
        ie = 0
        if( launch%compensated ) ic = 1
        if( launch%euclid ) ie = 1
        spec%name               = 'cartft_pose_normal_terms_kernel'
        spec%source             = HEAD//POWER//PIXEL//TREE
        spec%cuda_source        = CUDA_HEAD//CUDA_POWER//CUDA_PIXEL//CUDA_TREE
        spec%input_names        = [character(len=4) :: 'bank', 'obs', 'trv', 'tab', 'ent', 'sl', 'rb', 'cnt', 'fs']
        spec%output_names       = [character(len=4) :: 'part']
        spec%output_shapes      = [launch%nsum, launch%partials, launch%nq]
        spec%output_ranks       = [3]
        spec%output_dtypes      = [MLX_DTYPES%float32]
        spec%template_int_names = [character(len=6) :: 'NPIX', 'EE', 'OFF', 'TG', 'NSG', 'NS', 'EUCLID', 'PART', 'COMP']
        spec%template_ints      = [launch%npix, launch%e, launch%off, launch%tg, launch%nsg, launch%nsum, ie, &
                                   &launch%partials, ic]
        spec%grid               = [launch%tg * launch%nq, 1, 1]
        spec%threadgroup        = [launch%tg, 1, 1]
    end function cartft_fused_spec

    ! one launch of kern on inputs (bank, obs, trv, tab, ent, sl, rb, cnt, fs): the partials (nsum, partials, n) of
    ! the launch's n entries copied to the host
    subroutine cartft_fused_evaluate( kern, inputs, launch, partials, status )
        type(mlx_custom_kernel),   intent(in)  :: kern
        type(mlx_array),           intent(in)  :: inputs(:)
        type(cartft_fused_launch), intent(in)  :: launch
        real(real32), allocatable, intent(out) :: partials(:,:,:)
        integer,                   intent(out) :: status
        type(mlx_array), allocatable :: outs(:)
        real(real32),    allocatable :: buf(:,:,:)
        call kern%apply(inputs, outs, status)
        if( status /= 0 ) return
        call mlx_eval(outs(1), status=status)
        if( status /= 0 ) return
        allocate(buf(launch%nsum, launch%partials, launch%nq))
        call mlx_to(buf, outs(1), status=status)
        if( status /= 0 ) return
        partials = buf(:, :, 1:launch%n)
    end subroutine cartft_fused_evaluate

    ! the polar cut's kernel for ns samples a section, entries tile, tg threads a threadgroup, a bank of side ee with the
    ! origin offset off; outputs the three sections (ns, tile)
    function polar_cut_spec( ns, ee, off, tg, tile ) result(spec)
        integer, intent(in) :: ns, ee, off, tg, tile
        type(mlx_custom_kernel_spec) :: spec
        spec%name               = 'polar_cut_kernel'
        spec%source             = CUT_HEAD//CUT_SAMPLE
        spec%cuda_source        = CUT_CUDA_HEAD//CUT_CUDA_SAMPLE
        spec%input_names        = [character(len=4) :: 'bank', 'rows', 'rb', 'qx', 'qy', 'padf', 'cnt']
        spec%output_names       = [character(len=4) :: 'sect', 'd1', 'd2']
        spec%output_shapes      = [ns, tile, ns, tile, ns, tile]
        spec%output_ranks       = [2, 2, 2]
        spec%output_dtypes      = [MLX_DTYPES%complex64, MLX_DTYPES%complex64, MLX_DTYPES%complex64]
        spec%template_int_names = [character(len=3) :: 'NS', 'EE', 'OFF', 'TG']
        spec%template_ints      = [ns, ee, off, tg]
        spec%grid               = [tg * tile, 1, 1]
        spec%threadgroup        = [tg, 1, 1]
    end function polar_cut_spec

end module mlxf_toy_cartft_workspace_fused
