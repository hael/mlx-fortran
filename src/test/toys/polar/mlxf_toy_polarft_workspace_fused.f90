!@descr: the polar workspace's fused shift evaluation (test only, device): one custom kernel, its Metal and CUDA sources, spec and launch
! The kernel is the shift evaluation of the graph form (the loss, its two shift derivatives and the matrix's three sums
! of each entry of a tile) in one launch: one threadgroup per entry, each thread over the samples s, s + TG, ... with the
! graph's per-sample arithmetic (MLX's precise cosine and sine), each thread's sums compensated, simd_sum within each SIMD
! group and the SIMD groups' sums added by one thread in a fixed order. No two threads write one element and nothing is
! atomic: the result is repeatable. The kernel has a Metal and a CUDA source.
submodule (mlxf_toy_polarft_workspace) mlxf_toy_polarft_workspace_fused
use, intrinsic :: iso_fortran_env, only: int32
use mlxf,                          only: mlx_from, mlx_to, mlx_eval, mlx_default_device, MLX_DTYPES, MLX_DEVICES
use mlxf_test_defs,                only: POLAR_CONT_SOLVES, POLAR_CONT_TILE_FUSED
implicit none

character(len=1), parameter :: NL       = achar(10)
! the threads of a threadgroup (a multiple of 32)
integer,          parameter :: SHIFT_TG = 128

! the entry, its particle, reference slot, half and shift; a thread's compensated sums; inputs refs (complex64, flat:
! pftsz, nk, 2 nrefs), ptcl (complex64), ctf, ax, ay, wk (float), ient (int32, 3 x n: particle, reference slot, half,
! 1-based), rval (float, 3 x n: the shift), rpi (int32, pftsz x n: the reference's ring partner of each sample, 1-based),
! sgv (float, pftsz x n: its sign), cnt (int32, the entries). Disabling contraction keeps the graph's separate
! multiply and add roundings.
character(len=*), parameter :: HEAD = &
    &'#pragma clang fp contract(off)'//NL// &
    &'threadgroup float shm[NSG * NS];'//NL// &
    &'const uint e = threadgroup_position_in_grid.x;'//NL// &
    &'const uint t = thread_position_in_threadgroup.x;'//NL// &
    &'const uint lane = thread_index_in_simdgroup;'//NL// &
    &'const uint sg = simdgroup_index_in_threadgroup;'//NL// &
    &'if (e >= uint(cnt[0])) return;'//NL// &
    &'const uint ip = uint(ient[3 * e]) - 1u;'//NL// &
    &'const uint irs = uint(ient[3 * e + 1]) - 1u;'//NL// &
    &'const uint ih = uint(ient[3 * e + 2]) - 1u;'//NL// &
    &'const float sx = rval[3 * e];'//NL// &
    &'const float sy = rval[3 * e + 1];'//NL// &
    &'float acc[NS];'//NL// &
    &'float cmp[NS];'//NL// &
    &'for (int q = 0; q < NS; ++q) { acc[q] = 0.0f; cmp[q] = 0.0f; }'//NL

character(len=*), parameter :: SAMPLE = &
    &'for (uint s = t; s < uint(NP * NK); s += uint(TG)) {'//NL// &
    &'  const uint p = s % uint(NP);'//NL// &
    &'  const uint k = s / uint(NP);'//NL// &
    &'  const uint rp = uint(rpi[e * uint(NP) + p]) - 1u;'//NL// &
    &'  const float sgn = sgv[e * uint(NP) + p];'//NL// &
    &'  const float axr = ax[k * uint(NP) + rp];'//NL// &
    &'  const float ayr = ay[k * uint(NP) + rp];'//NL// &
    &'  const complex64_t rr = refs[(irs * uint(NK) + k) * uint(NP) + rp];'//NL// &
    &'  const complex64_t pt = ptcl[(ip * uint(NK) + k) * uint(NP) + p];'//NL// &
    &'  const float ct = ctf[(ip * uint(NK) + k) * uint(NP) + p];'//NL// &
    &'  const float w = wk[k + uint(NK) * ih];'//NL// &
    &'  const float arg = axr * sx + ayr * sy;'//NL// &
    &'  const float cs = metal::precise::cos(arg);'//NL// &
    &'  const float sn = metal::precise::sin(arg);'//NL// &
    &'  const float cre = rr.real * cs - rr.imag * sn;'//NL// &
    &'  const float cim = rr.real * sn + rr.imag * cs;'//NL// &
    &'  const float crr = cre * ct;'//NL// &
    &'  const float cri = cim * ct * sgn;'//NL// &
    &'  const float dr = crr - pt.real;'//NL// &
    &'  const float di = cri - pt.imag;'//NL// &
    &'  const float asx = axr * sgn;'//NL// &
    &'  const float asy = ayr * sgn;'//NL// &
    &'  const float cgxr = (-asx) * cri;'//NL// &
    &'  const float cgxi = asx * crr;'//NL// &
    &'  const float cgyr = (-asy) * cri;'//NL// &
    &'  const float cgyi = asy * crr;'//NL// &
    &'  float qs[NS];'//NL// &
    &'  qs[0] = (dr * dr + di * di) * w;'//NL// &
    &'  qs[1] = (cgxr * dr + cgxi * di) * w;'//NL// &
    &'  qs[2] = (cgyr * dr + cgyi * di) * w;'//NL// &
    &'  if (NS > 3) {'//NL// &
    &'    const float amp2 = (rr.real * rr.real + rr.imag * rr.imag) * ct * ct * w;'//NL// &
    &'    qs[3] = amp2 * axr * axr;'//NL// &
    &'    qs[4] = amp2 * axr * ayr;'//NL// &
    &'    qs[5] = amp2 * ayr * ayr;'//NL// &
    &'  }'//NL// &
    &'  for (int j = 0; j < NS; ++j) {'//NL// &
    &'    const float y = qs[j] - cmp[j];'//NL// &
    &'    const float z = acc[j] + y;'//NL// &
    &'    cmp[j] = (z - acc[j]) - y;'//NL// &
    &'    acc[j] = z;'//NL// &
    &'  }'//NL// &
    &'}'//NL

character(len=*), parameter :: TREE = &
    &'for (int j = 0; j < NS; ++j) {'//NL// &
    &'  const float v = simd_sum(acc[j]);'//NL// &
    &'  if (lane == 0) shm[sg * uint(NS) + uint(j)] = v;'//NL// &
    &'}'//NL// &
    &'threadgroup_barrier(mem_flags::mem_threadgroup);'//NL// &
    &'if (t == 0) {'//NL// &
    &'  for (int j = 0; j < NS; ++j) {'//NL// &
    &'    float s = 0.0f;'//NL// &
    &'    for (uint g = 0; g < uint(NSG); ++g) s += shm[g * uint(NS) + uint(j)];'//NL// &
    &'    sums[e * uint(NS) + uint(j)] = s;'//NL// &
    &'  }'//NL// &
    &'}'

! the same kernel for MLX's CUDA backend (see the Cartesian pose kernel's note): blocks of warps of 32, shared memory,
! __syncthreads and shuffles; every multiply that feeds an add or a subtract is __fmul_rn, which NVRTC never merges
character(len=*), parameter :: CUDA_HEAD = &
    &'typedef unsigned int uint;'//NL// &
    &'__shared__ float shm[NSG * NS];'//NL// &
    &'const uint e = blockIdx.x;'//NL// &
    &'const uint t = threadIdx.x;'//NL// &
    &'const uint lane = threadIdx.x % 32;'//NL// &
    &'const uint sg = threadIdx.x / 32;'//NL// &
    &'if (e >= uint(cnt[0])) return;'//NL// &
    &'const uint ip = uint(ient[3 * e]) - 1u;'//NL// &
    &'const uint irs = uint(ient[3 * e + 1]) - 1u;'//NL// &
    &'const uint ih = uint(ient[3 * e + 2]) - 1u;'//NL// &
    &'const float sx = rval[3 * e];'//NL// &
    &'const float sy = rval[3 * e + 1];'//NL// &
    &'float acc[NS];'//NL// &
    &'float cmp[NS];'//NL// &
    &'for (int q = 0; q < NS; ++q) { acc[q] = 0.0f; cmp[q] = 0.0f; }'//NL

character(len=*), parameter :: CUDA_SAMPLE = &
    &'for (uint s = t; s < uint(NP * NK); s += uint(TG)) {'//NL// &
    &'  const uint p = s % uint(NP);'//NL// &
    &'  const uint k = s / uint(NP);'//NL// &
    &'  const uint rp = uint(rpi[e * uint(NP) + p]) - 1u;'//NL// &
    &'  const float sgn = sgv[e * uint(NP) + p];'//NL// &
    &'  const float axr = ax[k * uint(NP) + rp];'//NL// &
    &'  const float ayr = ay[k * uint(NP) + rp];'//NL// &
    &'  const complex64_t rr = refs[(irs * uint(NK) + k) * uint(NP) + rp];'//NL// &
    &'  const complex64_t pt = ptcl[(ip * uint(NK) + k) * uint(NP) + p];'//NL// &
    &'  const float ct = ctf[(ip * uint(NK) + k) * uint(NP) + p];'//NL// &
    &'  const float w = wk[k + uint(NK) * ih];'//NL// &
    &'  const float arg = __fmul_rn(axr, sx) + __fmul_rn(ayr, sy);'//NL// &
    &'  const float cs = cosf(arg);'//NL// &
    &'  const float sn = sinf(arg);'//NL// &
    &'  const float cre = __fmul_rn(rr.real(), cs) - __fmul_rn(rr.imag(), sn);'//NL// &
    &'  const float cim = __fmul_rn(rr.real(), sn) + __fmul_rn(rr.imag(), cs);'//NL// &
    &'  const float crr = __fmul_rn(cre, ct);'//NL// &
    &'  const float cri = __fmul_rn(__fmul_rn(cim, ct), sgn);'//NL// &
    &'  const float dr = crr - pt.real();'//NL// &
    &'  const float di = cri - pt.imag();'//NL// &
    &'  const float asx = __fmul_rn(axr, sgn);'//NL// &
    &'  const float asy = __fmul_rn(ayr, sgn);'//NL// &
    &'  const float cgxr = __fmul_rn(-asx, cri);'//NL// &
    &'  const float cgxi = __fmul_rn(asx, crr);'//NL// &
    &'  const float cgyr = __fmul_rn(-asy, cri);'//NL// &
    &'  const float cgyi = __fmul_rn(asy, crr);'//NL// &
    &'  float qs[NS];'//NL// &
    &'  qs[0] = __fmul_rn(__fmul_rn(dr, dr) + __fmul_rn(di, di), w);'//NL// &
    &'  qs[1] = __fmul_rn(__fmul_rn(cgxr, dr) + __fmul_rn(cgxi, di), w);'//NL// &
    &'  qs[2] = __fmul_rn(__fmul_rn(cgyr, dr) + __fmul_rn(cgyi, di), w);'//NL// &
    &'  if (NS > 3) {'//NL// &
    &'    const float mod2 = __fmul_rn(rr.real(), rr.real()) + __fmul_rn(rr.imag(), rr.imag());'//NL// &
    &'    const float amp2 = __fmul_rn(__fmul_rn(__fmul_rn(mod2, ct), ct), w);'//NL// &
    &'    qs[3] = __fmul_rn(__fmul_rn(amp2, axr), axr);'//NL// &
    &'    qs[4] = __fmul_rn(__fmul_rn(amp2, axr), ayr);'//NL// &
    &'    qs[5] = __fmul_rn(__fmul_rn(amp2, ayr), ayr);'//NL// &
    &'  }'//NL// &
    &'  for (int j = 0; j < NS; ++j) {'//NL// &
    &'    const float y = qs[j] - cmp[j];'//NL// &
    &'    const float z = acc[j] + y;'//NL// &
    &'    cmp[j] = (z - acc[j]) - y;'//NL// &
    &'    acc[j] = z;'//NL// &
    &'  }'//NL// &
    &'}'//NL

! a source MLX refuses at compilation, the fallback's test
character(len=*), parameter :: REFUSED = 'mlxf_forced_kernel_refusal;'

character(len=*), parameter :: CUDA_TREE = &
    &'for (int j = 0; j < NS; ++j) {'//NL// &
    &'  float v = acc[j];'//NL// &
    &'  for (int sh = 16; sh > 0; sh /= 2) v += __shfl_down_sync(0xffffffffu, v, sh);'//NL// &
    &'  if (lane == 0) shm[sg * uint(NS) + uint(j)] = v;'//NL// &
    &'}'//NL// &
    &'__syncthreads();'//NL// &
    &'if (t == 0) {'//NL// &
    &'  for (int j = 0; j < NS; ++j) {'//NL// &
    &'    float s = 0.0f;'//NL// &
    &'    for (uint g = 0; g < uint(NSG); ++g) s += shm[g * uint(NS) + uint(j)];'//NL// &
    &'    sums[e * uint(NS) + uint(j)] = s;'//NL// &
    &'  }'//NL// &
    &'}'

contains

    module subroutine eval_shift_fused( self, rnd, t0, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        integer,                  intent(in)    :: t0
        integer,                  intent(out)   :: status
        type(mlx_custom_kernel_spec) :: kspec
        type(mlx_array)              :: ins(11)
        type(mlx_array), allocatable :: outs(:)
        real(real32),    allocatable :: tmp(:,:)
        integer,         allocatable :: idx(:)
        integer :: np, nk, tn, ns, nn, ik, j, conf(3)
        status = 1
        if( mlx_default_device() /= MLX_DEVICES%gpu )then
            self%msg = 'polarft_calc: refused: the fused shift evaluation runs on the GPU only'
            return
        endif
        np = self%cont%np
        nk = self%cont%nk
        tn = POLAR_CONT_TILE_FUSED(POLAR_CONT_SOLVES%shift)
        nn = min(tn, size(rnd%iptcl) - t0 + 1)
        ns = merge(6, 3, rnd%want_curv)
        ik = merge(2, 1, rnd%want_curv)
        if( rnd%refuse .neqv. self%shift_refuse )then
            if( allocated(self%shift_kern) ) deallocate(self%shift_kern)
            self%shift_conf   = 0
            self%shift_failed = .false.
            self%shift_refuse = rnd%refuse
        endif
        conf = [np, nk, tn]
        if( any(self%shift_conf(:, ik) /= conf) )then
            if( .not. allocated(self%shift_kern) ) allocate(self%shift_kern(2))
            call self%shift_kern(ik)%kill()
            kspec%name               = 'polar_shift_evaluation_kernel'
            kspec%source             = HEAD//SAMPLE//TREE
            kspec%cuda_source        = CUDA_HEAD//CUDA_SAMPLE//CUDA_TREE
            kspec%input_names        = [character(len=4) :: 'refs', 'ptcl', 'ctf', 'ax', 'ay', 'wk', 'ient', 'rval', 'rpi', &
                                        &'sgv', 'cnt']
            kspec%output_names       = [character(len=4) :: 'sums']
            kspec%output_shapes      = [ns, tn]
            kspec%output_ranks       = [2]
            kspec%output_dtypes      = [MLX_DTYPES%float32]
            kspec%template_int_names = [character(len=3) :: 'NP', 'NK', 'TG', 'NSG', 'NS']
            kspec%template_ints      = [np, nk, SHIFT_TG, SHIFT_TG / 32, ns]
            kspec%grid               = [SHIFT_TG * tn, 1, 1]
            kspec%threadgroup        = [SHIFT_TG, 1, 1]
            if( rnd%refuse )then
                kspec%source      = REFUSED
                kspec%cuda_source = REFUSED
            endif
            call self%shift_kern(ik)%new(kspec, status=j)
            if( j /= 0 )then
                self%msg = 'polarft_calc: the fused shift evaluation could not be built'
                return
            endif
            self%shift_conf(:, ik) = conf
            self%shift_failed(ik)  = .false.
        endif
        ! a kernel that failed to run is refused again for its shape without another build: MLX keeps no failed
        ! compilation, and each new try compiles the source again (about a second through NVRTC)
        if( self%shift_failed(ik) )then
            self%msg = 'polarft_calc: the fused shift evaluation failed to run'
            return
        endif
        idx = tile_index(rnd, t0, tn)
        ins(1)  = self%cont%refs
        ins(2)  = self%cont%ptcl
        ins(3)  = self%cont%ctf
        ins(4)  = self%cont%ax
        ins(5)  = self%cont%ay
        ins(6)  = self%cont%wk
        ins(7)  = mlx_from(rnd%ient(:, idx))
        ins(8)  = mlx_from(rnd%rval(:, idx))
        ins(9)  = mlx_from(rnd%rp(:, idx))
        ins(10) = mlx_from(rnd%sg(:, idx))
        ins(11) = mlx_from([int(tn, int32)])
        call self%shift_kern(ik)%apply(ins, outs, status)
        if( status == 0 ) call mlx_eval(outs(1), status=status)
        if( status /= 0 )then
            self%msg = 'polarft_calc: the fused shift evaluation failed to run'
            self%shift_failed(ik) = .true.
            return
        endif
        allocate(tmp(ns, tn))
        call mlx_to(tmp, outs(1), status=status)
        if( status == 0 ) rnd%sums(1:ns, t0:t0+nn-1) = tmp(:, 1:nn)
    end subroutine eval_shift_fused

end submodule mlxf_toy_polarft_workspace_fused
