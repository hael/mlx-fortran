!@descr: the toy reconstructor's pull (test only): one thread per voxel adds a batch's terms in SIMPLE's order, each voxel written once
! A stencil pre-pass first writes, per pixel and plane copy, the bases and normalised weights the host route states
! (the coordinate fma(k, r2, h r1), the base round(loc) - 1, half away from zero, the window's polynomial with every
! a b + c one rounding, the weights normalised by a reciprocal). The pull then walks the batch's copies in order: a
! test of the slab against its threadgroup's centre (taken alike by the group), against its own voxel, then the
! 6 x 6 pixels whose window can reach the voxel in SIMPLE's order (the colour of h, then k ascending), each read
! from the pre-pass; the register starts from the stored value and adds with one rounding a term. Registers and
! device memory only. The null insertion uploads a batch and leaves the grids.
submodule (mlxf_toy_reconstructor_workspace) mlxf_toy_reconstructor_workspace_pull
use mlxf,           only: mlx_last_error
use mlxf_test_defs, only: REC_FORMS
implicit none

character(len=1), parameter :: NL                  = achar(10)
! the kernel: buffers row-major and 0-based; voxel v = x + NH (y + NK z) of the grids (NH, NK, NK) with logical
! (x - 3, y - HK, z - HK); a packed plane (2 NYQ + 1, NYQ + 1) with (h, k) at (h + NYQ) + (2 NYQ + 1)(k + NYQ), plane
! p at offset PS p; rows (2, 3, NC) in the Fortran order, r1 and r2 of axis a at 6 c + 2 a and 6 c + 2 a + 1; par =
! (the copies NC, the copies of a plane NS, the tile's extents TX, TY, TZ: a threadgroup at the grid's edge holds
! fewer threads, so its tile is placed from its first thread and sized from par); the box N a template integer
character(len=*), parameter :: PULL_HEAD           = &
    &'const int NYQ = N / 2;'//NL// &
    &'const int NH = NYQ + 6;'//NL// &
    &'const int NK = N + 5;'//NL// &
    &'const int HK = NYQ + 2;'//NL// &
    &'const int PS = (2 * NYQ + 1) * (NYQ + 1);'//NL// &
    &'const int NC = par[0];'//NL// &
    &'const int NS = par[1];'//NL// &
    &'const uint3 gid = thread_position_in_grid;'//NL// &
    &'if (gid.x >= uint(NH) || gid.y >= uint(NK) || gid.z >= uint(NK)) return;'//NL// &
    &'const int vxyz[3] = {int(gid.x) - 3, int(gid.y) - HK, int(gid.z) - HK};'//NL// &
    &'const float fx = float(vxyz[0]);'//NL// &
    &'const float fy = float(vxyz[1]);'//NL// &
    &'const float fz = float(vxyz[2]);'//NL// &
    &'const int TX = par[2];'//NL// &
    &'const int TY = par[3];'//NL// &
    &'const int TZ = par[4];'//NL// &
    &'const uint3 org = gid - thread_position_in_threadgroup;'//NL// &
    &'const float cx = float(int(org.x) - 3) + 0.5f * float(TX - 1);'//NL// &
    &'const float cy = float(int(org.y) - HK) + 0.5f * float(TY - 1);'//NL// &
    &'const float cz = float(int(org.z) - HK) + 0.5f * float(TZ - 1);'//NL// &
    &'const float reach = 0.5f * metal::sqrt(float((TX - 1) * (TX - 1) + (TY - 1) * (TY - 1) + (TZ - 1) * '// &
    &'(TZ - 1))) + 2.6f;'//NL// &
    &'const uint v = gid.x + uint(NH) * (gid.y + uint(NK) * gid.z);'//NL// &
    &'float ar = num[v].real;'//NL// &
    &'float ai = num[v].imag;'//NL// &
    &'float ad = dens[v];'//NL// &
    &'const float twoow = coef[15];'//NL// &
    &'const float oneow = coef[16];'//NL
! per copy: the slab tests, the projection, the copy's scale and weight
character(len=*), parameter :: PULL_LOOP_ALL       = &
    &'for (int c = 0; c < NC; ++c) {'//NL
character(len=*), parameter :: PULL_COPY           = &
    &'  const uint o = 6u * uint(c);'//NL// &
    &'  const float r1[3] = {rows[o], rows[o + 2], rows[o + 4]};'//NL// &
    &'  const float r2[3] = {rows[o + 1], rows[o + 3], rows[o + 5]};'//NL// &
    &'  const float n0 = r1[1] * r2[2] - r1[2] * r2[1];'//NL// &
    &'  const float n1 = r1[2] * r2[0] - r1[0] * r2[2];'//NL// &
    &'  const float n2 = r1[0] * r2[1] - r1[1] * r2[0];'//NL
character(len=*), parameter :: PULL_TILE_TEST      = &
    &'  if (metal::fabs(cx * n0 + cy * n1 + cz * n2) > reach) continue;'//NL
character(len=*), parameter :: PULL_COPY_REST      = &
    &'  if (metal::fabs(fx * n0 + fy * n1 + fz * n2) > 2.599f) continue;'//NL// &
    &'  const float hv = fx * r1[0] + fy * r1[1] + fz * r1[2];'//NL// &
    &'  const float kv = fx * r2[0] + fy * r2[1] + fz * r2[2];'//NL// &
    &'  const int h0 = int(metal::floor(hv)) - 2;'//NL// &
    &'  const int k0 = int(metal::floor(kv)) - 2;'//NL// &
    &'  const uint pofs = uint(PS) * uint(c / NS);'//NL// &
    &'  const float scl = 4.0f * wts[c];'//NL// &
    &'  const float dw = wts[c];'//NL
! the candidates: per colour l the one h of [h0, h0 + 5] with (h + NYQ) mod 6 = l, then k ascending; the disc and
! the prepared plane's limits; the data (the conjugate of the mate where k > 0) and its floor
character(len=*), parameter :: PULL_SCAN           = &
    &'  for (int l = 0; l < 6; ++l) {'//NL// &
    &'    const int h = h0 + (((l - h0 - NYQ) % 6) + 6) % 6;'//NL// &
    &'    if (h < -NYQ || h > NYQ) continue;'//NL// &
    &'    for (int k = k0; k < k0 + 6; ++k) {'//NL// &
    &'      if (k < -NYQ || k > NYQ - 1 || h * h + k * k > NYQ * (NYQ + 1)) continue;'//NL// &
    &'      const int hs = (k <= 0) ? h : -h;'//NL// &
    &'      const int ks = (k <= 0) ? k : -k;'//NL// &
    &'      const uint ip = pofs + uint((hs + NYQ) + (2 * NYQ + 1) * (ks + NYQ));'//NL// &
    &'      const complex64_t cz0 = cpl[ip];'//NL// &
    &'      const float cre = cz0.real;'//NL// &
    &'      const float cim = (k <= 0) ? cz0.imag : -cz0.imag;'//NL// &
    &'      const float qv = qpl[ip];'//NL// &
    &'      if (metal::fabs(cre) + metal::fabs(cim) <= 1.0e-10f && qv <= 1.0e-10f) continue;'//NL
! the stencil of the pixel per axis from the pre-pass: its base, the voxel's place in it and its weight; the skip of
! three negative h taps; then the voxel's weight wx (wy wz) and the terms added
character(len=*), parameter :: PULL_STENCIL_HEAD   = &
    &'      int t0[3];'//NL// &
    &'      float wsel[3];'//NL// &
    &'      bool reach_v = true;'//NL
character(len=*), parameter :: PULL_STENCIL_READ   = &
    &'      const uint pq = uint((h + NYQ) + (2 * NYQ + 1) * (k + NYQ)) + uint((2 * NYQ + 1) * (2 * NYQ)) * uint(c);'// &
    &NL// &
    &'      for (int a = 0; a < 3; ++a) {'//NL// &
    &'        t0[a] = tz[3u * pq + uint(a)];'//NL// &
    &'        const int oa = vxyz[a] - t0[a];'//NL// &
    &'        if (oa < 0 || oa > 2) { reach_v = false; break; }'//NL// &
    &'        wsel[a] = w9[9u * pq + uint(3 * a + oa)];'//NL// &
    &'      }'//NL
character(len=*), parameter :: PULL_TERMS          = &
    &'      if (!reach_v || t0[0] + 2 < 0) continue;'//NL// &
    &'      const float ww = wsel[0] * (wsel[1] * wsel[2]);'//NL// &
    &'      ar = metal::fma(cre * scl, ww, ar);'//NL// &
    &'      ai = metal::fma(cim * scl, ww, ai);'//NL// &
    &'      ad = metal::fma(qv * dw, ww, ad);'//NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'}'//NL
! the pre-pass: one thread per pixel (h, k) of the disc and plane copy c, its bases and its three normalised weights
! per axis by the pull's own statements; buffers row-major and 0-based, pixel q = (h + NYQ) + (2 NYQ + 1)(k + NYQ)
! + (2 NYQ + 1)(2 NYQ) c, tz (3, q) and w9 (9, q) with weight j of axis a at 3 a + j
character(len=*), parameter :: PRE_SRC             = &
    &'const int NYQ = N / 2;'//NL// &
    &'const int NC = par[0];'//NL// &
    &'const uint3 gid = thread_position_in_grid;'//NL// &
    &'if (gid.x >= uint(2 * NYQ + 1) || gid.y >= uint(2 * NYQ) || gid.z >= uint(NC)) return;'//NL// &
    &'const int h = int(gid.x) - NYQ;'//NL// &
    &'const int k = int(gid.y) - NYQ;'//NL// &
    &'if (h * h + k * k > NYQ * (NYQ + 1)) return;'//NL// &
    &'const uint o = 6u * gid.z;'//NL// &
    &'const uint pq = gid.x + uint(2 * NYQ + 1) * gid.y + uint((2 * NYQ + 1) * (2 * NYQ)) * gid.z;'//NL// &
    &'const float twoow = coef[15];'//NL// &
    &'const float oneow = coef[16];'//NL// &
    &'for (int a = 0; a < 3; ++a) {'//NL// &
    &'  const float r1a = rows[o + 2u * uint(a)];'//NL// &
    &'  const float r2a = rows[o + 2u * uint(a) + 1u];'//NL// &
    &'  const float loc = metal::fma(float(k), r2a, float(h) * r1a);'//NL// &
    &'  const int t = int(metal::round(loc)) - 1;'//NL// &
    &'  tz[3u * pq + uint(a)] = t;'//NL// &
    &'  float w[3];'//NL// &
    &'  for (int j = 0; j < 3; ++j) {'//NL// &
    &'    const float x = float(t + j) - loc;'//NL// &
    &'    const float q = twoow * x;'//NL// &
    &'    const float u = metal::max(0.0f, metal::fma(-q, q, 1.0f));'//NL// &
    &'    float p = coef[14];'//NL// &
    &'    for (int cc = 13; cc >= 0; --cc) p = metal::fma(p, u, coef[cc]);'//NL// &
    &'    w[j] = oneow * p;'//NL// &
    &'  }'//NL// &
    &'  const float rs = metal::precise::divide(1.0f, (w[0] + w[1]) + w[2]);'//NL// &
    &'  for (int j = 0; j < 3; ++j) w9[9u * pq + uint(3 * a + j)] = w[j] * rs;'//NL// &
    &'}'
character(len=*), parameter :: PULL_WRITE          = &
    &'onum[v] = complex64_t(ar, ai);'//NL// &
    &'odens[v] = ad;'
! the pull and the pre-pass for MLX's CUDA backend: the Metal pieces' statements with the thread's place from its
! block and index (the tile's origin the block's first thread: MLX launches whole blocks, and the grid guards
! return the threads past the grids), unsigned int for uint, sqrtf, fabsf, floorf, fmaf, roundf (half away from
! zero), fmaxf, __fdiv_rn (the IEEE division) and complex64_t's real() and imag(); the other pieces serve both
character(len=*), parameter :: PULL_CUDA_HEAD      = &
    &'typedef unsigned int uint;'//NL// &
    &'const int NYQ = N / 2;'//NL// &
    &'const int NH = NYQ + 6;'//NL// &
    &'const int NK = N + 5;'//NL// &
    &'const int HK = NYQ + 2;'//NL// &
    &'const int PS = (2 * NYQ + 1) * (NYQ + 1);'//NL// &
    &'const int NC = par[0];'//NL// &
    &'const int NS = par[1];'//NL// &
    &'const uint3 gid = make_uint3(blockIdx.x * blockDim.x + threadIdx.x, blockIdx.y * blockDim.y + threadIdx.y, '// &
    &'blockIdx.z * blockDim.z + threadIdx.z);'//NL// &
    &'if (gid.x >= uint(NH) || gid.y >= uint(NK) || gid.z >= uint(NK)) return;'//NL// &
    &'const int vxyz[3] = {int(gid.x) - 3, int(gid.y) - HK, int(gid.z) - HK};'//NL// &
    &'const float fx = float(vxyz[0]);'//NL// &
    &'const float fy = float(vxyz[1]);'//NL// &
    &'const float fz = float(vxyz[2]);'//NL// &
    &'const int TX = par[2];'//NL// &
    &'const int TY = par[3];'//NL// &
    &'const int TZ = par[4];'//NL// &
    &'const uint3 org = make_uint3(blockIdx.x * blockDim.x, blockIdx.y * blockDim.y, blockIdx.z * blockDim.z);'//NL// &
    &'const float cx = float(int(org.x) - 3) + 0.5f * float(TX - 1);'//NL// &
    &'const float cy = float(int(org.y) - HK) + 0.5f * float(TY - 1);'//NL// &
    &'const float cz = float(int(org.z) - HK) + 0.5f * float(TZ - 1);'//NL// &
    &'const float reach = 0.5f * sqrtf(float((TX - 1) * (TX - 1) + (TY - 1) * (TY - 1) + (TZ - 1) * '// &
    &'(TZ - 1))) + 2.6f;'//NL// &
    &'const uint v = gid.x + uint(NH) * (gid.y + uint(NK) * gid.z);'//NL// &
    &'float ar = num[v].real();'//NL// &
    &'float ai = num[v].imag();'//NL// &
    &'float ad = dens[v];'//NL// &
    &'const float twoow = coef[15];'//NL// &
    &'const float oneow = coef[16];'//NL
character(len=*), parameter :: PULL_CUDA_TILE_TEST = &
    &'  if (fabsf(cx * n0 + cy * n1 + cz * n2) > reach) continue;'//NL
character(len=*), parameter :: PULL_CUDA_COPY_REST = &
    &'  if (fabsf(fx * n0 + fy * n1 + fz * n2) > 2.599f) continue;'//NL// &
    &'  const float hv = fx * r1[0] + fy * r1[1] + fz * r1[2];'//NL// &
    &'  const float kv = fx * r2[0] + fy * r2[1] + fz * r2[2];'//NL// &
    &'  const int h0 = int(floorf(hv)) - 2;'//NL// &
    &'  const int k0 = int(floorf(kv)) - 2;'//NL// &
    &'  const uint pofs = uint(PS) * uint(c / NS);'//NL// &
    &'  const float scl = 4.0f * wts[c];'//NL// &
    &'  const float dw = wts[c];'//NL
character(len=*), parameter :: PULL_CUDA_SCAN      = &
    &'  for (int l = 0; l < 6; ++l) {'//NL// &
    &'    const int h = h0 + (((l - h0 - NYQ) % 6) + 6) % 6;'//NL// &
    &'    if (h < -NYQ || h > NYQ) continue;'//NL// &
    &'    for (int k = k0; k < k0 + 6; ++k) {'//NL// &
    &'      if (k < -NYQ || k > NYQ - 1 || h * h + k * k > NYQ * (NYQ + 1)) continue;'//NL// &
    &'      const int hs = (k <= 0) ? h : -h;'//NL// &
    &'      const int ks = (k <= 0) ? k : -k;'//NL// &
    &'      const uint ip = pofs + uint((hs + NYQ) + (2 * NYQ + 1) * (ks + NYQ));'//NL// &
    &'      const complex64_t cz0 = cpl[ip];'//NL// &
    &'      const float cre = cz0.real();'//NL// &
    &'      const float cim = (k <= 0) ? cz0.imag() : -cz0.imag();'//NL// &
    &'      const float qv = qpl[ip];'//NL// &
    &'      if (fabsf(cre) + fabsf(cim) <= 1.0e-10f && qv <= 1.0e-10f) continue;'//NL
character(len=*), parameter :: PULL_CUDA_TERMS     = &
    &'      if (!reach_v || t0[0] + 2 < 0) continue;'//NL// &
    &'      const float ww = wsel[0] * (wsel[1] * wsel[2]);'//NL// &
    &'      ar = fmaf(cre * scl, ww, ar);'//NL// &
    &'      ai = fmaf(cim * scl, ww, ai);'//NL// &
    &'      ad = fmaf(qv * dw, ww, ad);'//NL// &
    &'    }'//NL// &
    &'  }'//NL// &
    &'}'//NL
character(len=*), parameter :: PRE_CUDA_SRC        = &
    &'typedef unsigned int uint;'//NL// &
    &'const int NYQ = N / 2;'//NL// &
    &'const int NC = par[0];'//NL// &
    &'const uint3 gid = make_uint3(blockIdx.x * blockDim.x + threadIdx.x, blockIdx.y * blockDim.y + threadIdx.y, '// &
    &'blockIdx.z * blockDim.z + threadIdx.z);'//NL// &
    &'if (gid.x >= uint(2 * NYQ + 1) || gid.y >= uint(2 * NYQ) || gid.z >= uint(NC)) return;'//NL// &
    &'const int h = int(gid.x) - NYQ;'//NL// &
    &'const int k = int(gid.y) - NYQ;'//NL// &
    &'if (h * h + k * k > NYQ * (NYQ + 1)) return;'//NL// &
    &'const uint o = 6u * gid.z;'//NL// &
    &'const uint pq = gid.x + uint(2 * NYQ + 1) * gid.y + uint((2 * NYQ + 1) * (2 * NYQ)) * gid.z;'//NL// &
    &'const float twoow = coef[15];'//NL// &
    &'const float oneow = coef[16];'//NL// &
    &'for (int a = 0; a < 3; ++a) {'//NL// &
    &'  const float r1a = rows[o + 2u * uint(a)];'//NL// &
    &'  const float r2a = rows[o + 2u * uint(a) + 1u];'//NL// &
    &'  const float loc = fmaf(float(k), r2a, float(h) * r1a);'//NL// &
    &'  const int t = int(roundf(loc)) - 1;'//NL// &
    &'  tz[3u * pq + uint(a)] = t;'//NL// &
    &'  float w[3];'//NL// &
    &'  for (int j = 0; j < 3; ++j) {'//NL// &
    &'    const float x = float(t + j) - loc;'//NL// &
    &'    const float q = twoow * x;'//NL// &
    &'    const float u = fmaxf(0.0f, fmaf(-q, q, 1.0f));'//NL// &
    &'    float p = coef[14];'//NL// &
    &'    for (int cc = 13; cc >= 0; --cc) p = fmaf(p, u, coef[cc]);'//NL// &
    &'    w[j] = oneow * p;'//NL// &
    &'  }'//NL// &
    &'  const float rs = __fdiv_rn(1.0f, (w[0] + w[1]) + w[2]);'//NL// &
    &'  for (int j = 0; j < 3; ++j) w9[9u * pq + uint(3 * a + j)] = w[j] * rs;'//NL// &
    &'}'

contains

    module subroutine set_form( self, form, tile, refuse )
        class(reconstructor_workspace), intent(inout) :: self
        integer,                        intent(in)    :: form, tile(3)
        logical,              optional, intent(in)    :: refuse
        type(mlx_custom_kernel_spec) :: spec
        integer                      :: st
        logical                      :: l_refuse
        l_refuse = .false.
        if( present(refuse) ) l_refuse = refuse
        self%form = form
        if( form /= REC_FORMS%pull ) return
        if( all(tile == self%tile) .and. form == self%kform .and. (l_refuse .eqv. self%refuse_kernels) ) return
        self%tile           = tile
        self%kform          = form
        self%refuse_kernels = l_refuse
        spec = pull_spec(self%n, tile)
        ! the fallback's test: a spec without the source of any backend, which MLX refuses
        if( self%refuse_kernels ) spec = mlx_custom_kernel_spec(name=spec%name)
        call self%pull_kern%new(spec, status=st)
        if( st /= 0 )then
            write(*,'(a)') 'reconstructor: the pull''s kernel is refused ('//mlx_last_error()//'); the graph form inserts'
            self%form  = REC_FORMS%graph
            self%kform = -1
            return
        endif
        self%nkernels = self%nkernels + 1
        self%coefd    = mlx_from(self%coef)
        self%pre_cap  = 0
    end subroutine set_form

    module function pull_spec( n, tile ) result(spec)
        integer, intent(in) :: n, tile(3)
        type(mlx_custom_kernel_spec) :: spec
        integer                      :: nh, nk
        nh = n / 2 + HALO_LOW + HALO + 1
        nk = n + 2 * HALO + 1
        spec%name               = 'rec_insert_pull'
        spec%source             = PULL_HEAD//PULL_LOOP_ALL//PULL_COPY//PULL_TILE_TEST//PULL_COPY_REST//PULL_SCAN// &
            &PULL_STENCIL_HEAD//PULL_STENCIL_READ//PULL_TERMS//PULL_WRITE
        spec%cuda_source        = PULL_CUDA_HEAD//PULL_LOOP_ALL//PULL_COPY//PULL_CUDA_TILE_TEST//PULL_CUDA_COPY_REST// &
            &PULL_CUDA_SCAN//PULL_STENCIL_HEAD//PULL_STENCIL_READ//PULL_CUDA_TERMS//PULL_WRITE
        spec%input_names        = [character(len=4) :: 'num', 'dens', 'cpl', 'qpl', 'rows', 'wts', 'coef', 'par', 'tz', &
            &'w9']
        spec%output_names       = [character(len=5) :: 'onum', 'odens']
        spec%grid               = [nh, nk, nk]
        spec%threadgroup        = tile
        spec%output_shapes      = [nh * nk * nk, nh * nk * nk]
        spec%output_dtypes      = [MLX_DTYPES%complex64, MLX_DTYPES%float32]
        spec%template_int_names = [character(len=1) :: 'N']
        spec%template_ints      = [n]
    end function pull_spec

    module function prepass_spec( n, cap ) result(spec)
        integer, intent(in) :: n, cap
        type(mlx_custom_kernel_spec) :: spec
        integer                      :: nyq, pp
        nyq = n / 2
        pp  = (2 * nyq + 1) * (2 * nyq)
        spec%name               = 'rec_stencil_prepass'
        spec%source             = PRE_SRC
        spec%cuda_source        = PRE_CUDA_SRC
        spec%input_names        = [character(len=4) :: 'rows', 'coef', 'par']
        spec%output_names       = [character(len=2) :: 'tz', 'w9']
        spec%grid               = [2 * nyq + 1, 2 * nyq, cap]
        spec%threadgroup        = [32, 8, 1]
        spec%output_shapes      = [3 * pp * cap, 9 * pp * cap]
        spec%output_dtypes      = [MLX_DTYPES%int32, MLX_DTYPES%float32]
        spec%template_int_names = [character(len=1) :: 'N']
        spec%template_ints      = [n]
    end function prepass_spec

    module logical function pull_kernels_build()
        type(mlx_custom_kernel) :: k
        integer                 :: st1, st2
        call k%new(pull_spec(8, [8, 8, 8]), status=st1)
        call k%new(prepass_spec(8, 1), status=st2)
        pull_kernels_build = st1 == 0 .and. st2 == 0
        call k%kill()
    end function pull_kernels_build

    module subroutine insert_pull( self, cpl, qpl, rows, wts )
        class(reconstructor_workspace), intent(inout) :: self
        complex(real32),                intent(in)    :: cpl(:,:,:)
        real(real32),                   intent(in)    :: qpl(:,:,:), rows(:,:,:), wts(:)
        type(mlx_array), allocatable :: outs(:), pre(:)
        type(mlx_array)              :: cpd, qpd, rowd, wtd, pard
        integer                      :: st, nc
        call self%wait()
        nc   = size(rows, 3)
        cpd  = mlx_from(cpl)
        qpd  = mlx_from(qpl)
        rowd = mlx_from(rows)
        wtd  = mlx_from(wts)
        pard = mlx_from([nc, nc / size(cpl, 3), self%tile])
        if( nc > self%pre_cap ) call make_prepass(self, nc)
        if( self%form /= REC_FORMS%pull )then
            ! MLX refused the pre-pass: the graph form inserts this batch and the following ones
            call self%insert_graph(cpl, qpl, rows, wts)
            return
        endif
        call self%pre_kern%apply([rowd, self%coefd, pard], pre, st)
        if( st == 0 ) call self%pull_kern%apply([self%num, self%dens, cpd, qpd, rowd, wtd, self%coefd, pard, pre(1), &
            &pre(2)], outs, st)
        if( st /= 0 )then
            self%msg = 'reconstructor: refused: the pull did not launch'
            return
        endif
        self%num  = outs(1)
        self%dens = outs(2)
        call mlx_async_eval([self%num, self%dens])
        self%pending  = .true.
        self%l_packed = .false.
    end subroutine insert_pull

    ! the pre-pass's kernel object for batches of up to cap copies: its outputs hold every pixel of the padded
    ! (2 nyq + 1, 2 nyq) square for cap copies, the threads beyond a batch's copies return. MLX refuses it only where
    ! it refuses the pull, whose backends' sources it shares; a refusal leaves the graph form
    subroutine make_prepass( self, cap )
        class(reconstructor_workspace), intent(inout) :: self
        integer,                        intent(in)    :: cap
        integer :: st
        call self%pre_kern%new(prepass_spec(self%n, cap), status=st)
        if( st /= 0 )then
            write(*,'(a)') 'reconstructor: the pre-pass''s kernel is refused ('//mlx_last_error()//'); the graph form '//&
                &'inserts'
            self%form  = REC_FORMS%graph
            self%kform = -1
            return
        endif
        self%pre_cap  = cap
        self%nkernels = self%nkernels + 1
    end subroutine make_prepass

    module subroutine insert_null( self, cpl, qpl, rows, wts )
        class(reconstructor_workspace), intent(inout) :: self
        complex(real32),                intent(in)    :: cpl(:,:,:)
        real(real32),                   intent(in)    :: qpl(:,:,:), rows(:,:,:), wts(:)
        type(mlx_array) :: cpd, qpd, rowd, wtd
        integer         :: st
        call self%wait()
        cpd  = mlx_from(cpl)
        qpd  = mlx_from(qpl)
        rowd = mlx_from(rows)
        wtd  = mlx_from(wts)
        call mlx_eval([cpd, qpd, rowd, wtd], status=st)
        if( st /= 0 ) self%msg = 'reconstructor: refused: the batch could not be uploaded'
        self%l_packed = .false.
    end subroutine insert_null

end submodule mlxf_toy_reconstructor_workspace_pull
