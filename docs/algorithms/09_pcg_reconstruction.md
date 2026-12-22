# 9. The PCG reconstruction

> **Historical study.** This page describes the retired prototypes. Code links point to
> the archive where applicable. See [SIMPLE's GPU implementation](../guides/simple_gpu.md)
> for current application code and [the binding tests](../../src/core/) for library checks.

SIMPLE can reconstruct the 3D map by solving the regularised normal equations of reconstruction with
preconditioned conjugate gradients (PCG). Every step of the solve is a 3D Fourier transform, element-wise work
or a reduction, on volumes that never need to leave the GPU, and only a few scalars per iteration matter to
the host. It is the computation the library's design fits most directly, and the one where the absence of
double precision on the GPU had to be answered first, because SIMPLE forms its inner products and step sizes in
double. This page gives the operator, the solve, the split between host and device, and the measurements. The
implementation is `reconstructor` and the engine `pcg_solve` under
[`src/test/toys/recon/`](https://github.com/hael/mlx-fortran/tree/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/src/test/toys/recon).

Why it matters: in one recorded SIMPLE refinement (37,502 particles at box 240, on another machine) the PCG
assemblies summed to 940 s of 3,929 s.

## What it computes

The inputs are the master process's raw packed accumulators of one half of the data, summed over the part
processes: B, the inserted numerator (CTF times data), and D, the inserted density (CTF squared), both on the
padded Fourier lattice of side M = 2N, in SIMPLE's packed layout (M/2 + 1, M, M). On the host the toy can also
make them itself, as SIMPLE's workers do: prepared planes (the CTF times the particle, and the CTF squared) go into
the padded lattice through the three-tap window by SIMPLE's batch walk, in which each thread owns a range of
layers for a whole chunk of the batch and adds only the taps inside it. Per particle and symmetry copy the walk
makes one sweep, rows ascending in h and samples ascending in k, with a window that wraps around the lattice
deposited in its place, so every element receives its additions in that one order whatever the ranges and the
team. The accumulators keep only the half of the lattice their readers take (the rows h >= 0, the rows a window
reaches just below them, the wrapped Nyquist row, and one row that collects the taps nothing reads). The walk's
words equal those of a serial reference written after SIMPLE's own at every team and range layout, and against
the lattice oracle fed the same planes they agree within 1.6e-6 of the largest magnitude at N = 8, 16 and 32. The
assembly (`end_accum`) folds the open accumulators first and turns them into:

- the **kernel spectrum** K̂: D inside a cut-off (N + 3), inverse-transformed, divided by the window's
  apodisation on the lattice, transformed back, the real part;
- the **right-hand side** b: the inverse transform of B, centred, cropped to the N-cube, divided by the
  envelope, masked;
- the **preconditioner's spectrum**, from the density's shell statistics (a floor per shell, thresholds), and the
  ridge λ. The statistics are sums in double, each layer of the lattice summed by one thread and the layers added
  in order, so they do not depend on the team.

The **operator** applied to a volume p of side N is

```
H p = mask · ( crop( F⁻¹( K̂ · F( pad(mask · p) ) ) ) + λ · mask · p )
```

with F the real 3D transform at the padded size, pad an embedding into the M-cube and crop its inverse; the
**preconditioner** is the same pad and transforms around a division by the density plus its floor, between two
multiplications by the envelope, then the mask. The solver is standard PCG.

The embedding is at the corner of the padded cube, through the transform's length, where SIMPLE embeds at the
centre. The two operators are equal: a centred embedding is a corner embedding followed by a periodic
translation, and a translation commutes with a Fourier multiplier. The explicit matrix the tests build uses the
centred embedding, so the equality is checked, not assumed.

Counts: the assembly takes 3 padded transforms; a solve of m iterations from a zero start takes 4m + 2⌊m/25⌋, so
8 at SIMPLE's 2 iterations and 20 at 5. SIMPLE never runs more than 5 iterations: 2 in production and 5 for the
final map.

## The split between host and device

**On the device,** resident from the assembly to `kill`: the kernel and preconditioner spectra, the envelope,
the mask and the right-hand side; for the length of a solve, the vectors x, r, p, Hp and z. The transforms,
the pointwise work, the vector updates and the first stage of every inner product run there.

**The inner products.** A device dot product returns `sum(a * b, dim=1)`: N² float32 partial sums, each a sum
of the N products along one line of the volume. The engine evaluates all the dot products of one wait together,
copies the partial sums out and adds each set in double on the host. The step sizes α and β and both stopping
tests (the relative residual and the relative step) are host doubles; α and β go back to the device rounded once
to float32, exactly as SIMPLE applies its double scalars to single-precision vectors.

**Two waits per iteration,** because the recurrence needs two host doubles in order: the first returns p·Hp (for
α); the second, after the update and the preconditioning, returns r·r, x·x, p·p and r·z (for the tests and β).
With one wait at the end of the assembly, one before the loop and one for the map, a solve has 7 waits at 2
iterations and 13 at 5. A wait costs 0.163 ms at N = 160 and 0.168 ms at N = 256 (the evaluation and copy of the
N² partial sums, median of 100); at N = 256 under 5 iterations an iteration takes 0.036 s, and its two
waits 0.34 ms, 0.9 % of it.

**On the host route** the inner product is SIMPLE's: float32 products summed along each line of the volume, the
line sums added in double in line order, so that a team of four threads gives one thread's bits.

**On the host:** the envelopes, the window and its mask; the density's shell statistics (the ridge's scale, the
preconditioner's floors and thresholds), read over a view of the device's density without a copy; the stopping
rules and the scalars.

Why this split and not the alternatives: three ways of forming the scalars on the device were set against it.
A float32 sum on the device lands 1.20e-7 and 1.34e-7 from the double sum (at N = 160 and 256) where the
line sums added in double land 5.9e-9 and 6.4e-9, and the alternatives that remove waits could save at most what
the waits cost, 0.3 to 0.5 % of the driver. [Page 11](11_precision.md) gives the numbers.

## How it is judged

The tests build the problem twice: once on the device and once in the double-precision oracle, which forms
explicit matrices, factors them by Cholesky and solves by its own PCG, sharing no code with the device's
operator. The fixture covers all orientations: P = 4N planes whose normals form a golden-angle spiral on the
hemisphere, two Gaussian blobs, three CTF forms in turn; its generator deposits by the oracle's lattice rules and
equals the oracle's lattice bit for bit at N = 8 and 32. The oracle receives B and D rounded once to float32,
the values the device receives, so the comparison measures the arithmetic and not the inputs' rounding.

Two systems are run. **System P** is SIMPLE's: an absolute ridge of 1e-3, exactly 2 or 5 iterations, judged
iterate by iterate against the oracle's iterates, since SIMPLE never runs a residual test. **System R** has a
relative ridge of 0.05 and the engine's own stopping rules (a relative residual of 1e-4 and a relative step of
1.5e-2, at most 50 iterations; or the residual alone, at most 200), and tests the stops.

- The operator, preconditioner, spectra, ridge and right-hand side agree with the oracle within one or two
  float32 roundings: at most 4.9e-7 relative at N = 8 and 32, 3.0e-7 at N = 160 and 2.5e-7 at N = 256.
- Under 2 and 5 iterations the iterates agree with the oracle's within 6e-6 at N = 8 and 32, and the reported
  residuals with the oracle's true residuals within 2.1e-7 of |b| at N = 160 and 7.7e-8 at N = 256.
- The device stops where the oracle stops, by the same test.
- Maps and residual histories are bit for bit equal across passes and across invocations at N = 160 and 256.
- Eighteen planted defects each fail their named check.

## What was measured

One half's assembly from the raw accumulators to the shipped map on the host, the GPU, a Release build, best of
three, two invocations bit for bit equal:

| N (padded) | System, iterations | Driver | Assembly | Solve | Per iteration | MLX peak |
| --- | --- | --- | --- | --- | --- | --- |
| 160 (320³) | P, 2 (production) | 0.084 s | 0.060 s | 0.023 s | 0.012 s | 3.39e9 B |
| 160 (320³) | P, 5 (final map) | 0.105 s | 0.058 s | 0.047 s | 0.009 s | 3.39e9 B |
| 256 (512³) | P, 2 | 0.332 s | 0.247 s | 0.085 s | 0.043 s | 1.14e10 B |
| 256 (512³) | P, 5 | 0.413 s | 0.231 s | 0.182 s | 0.036 s | 1.14e10 B |
| 160 (320³) | R, 31 (step test) | 0.320 s | 0.060 s | 0.260 s | 0.008 s | 3.69e9 B |
| 256 (512³) | R, 28 (step test) | 1.203 s | 0.251 s | 0.952 s | 0.034 s | 1.47e10 B |

MLX's CPU device with the same graph takes 1.99 s (2 iterations) and 3.82 s (5) at N = 160 and 8.52 s (2) at
N = 256, with one core busy: the GPU is 24 to 36 times faster. **SIMPLE itself was not measured:** no record of
its PCG solve at these boxes is in hand, so no speed-up over SIMPLE is claimed.

**Nothing to fuse.** At N = 256 the solve under 2 iterations takes 0.0852 s, of which the transform pairs alone
take 0.0462 s; under 5 iterations 0.1817 s and 0.1156 s (at N = 160: 0.0235 and 0.0118 s; 0.0457 and 0.0299 s).
The rest of the time is in the assembly: 56 to 74 % of the driver at N = 256, mostly the host's statistics of the
density (about 0.17 s of the assembly's 0.23 to 0.25 s) and the finalisation's transforms. So the ceilings, measured
on the driver at N = 256, bound what any second form could gain: a pointwise kernel that cost nothing, 1.13
(2 iterations) and 1.19 (5) times; removing every wait, 0.3 to 0.5 %; a compiled iteration, at most the solve's
non-transform time, the same 1.13 and 1.19. None can reach 1.30, so none was written. The next target, if the
assembly must go faster, is the host's density statistics.

**Memory.** MLX's peak is 3.39e9 bytes at N = 160 and 1.14e10 bytes at N = 256 under 2 and 5 iterations, against a
resident set of 1.08e9 bytes at N = 256 (counted from the arrays one half's solve holds): MLX's GPU transforms
need much working memory, and one forward and inverse pair at 512³ alone peaks at 6.0e9 bytes.

**Against a CPU route.** The assembly and the solve on host arrays with FFTW's threaded transforms, and with the
GPU, on the same threads, are the workflow `pcg` of [page 13](13_cpu_and_gpu.md). The host route plans its
transforms as SIMPLE does: by measurement only for a padded side of 200 or more with a prime factor above 5, and by
FFTW's estimate otherwise, where a measured plan gains less than it costs.

## A finding for SIMPLE

On the fully covered fixture SIMPLE's preconditioner makes the iterates worse, not better. It is zero beyond the
native Nyquist sphere by design, and the support's vectors that live there get preconditioned eigenvalues near
1e-4 against a median of 39: the preconditioned block's condition number is 1.3e6 against 122 without it. After 2
and 5 iterations of system R the iterates are 0.40 and 0.28 from the exact solution with the preconditioner and
0.23 and 0.14 without it at N = 8 (0.68 and 0.36 against 0.31 and 0.19 at N = 32). Whether this holds on real data
at SIMPLE's boxes is SIMPLE's question; the reference implementation reproduces SIMPLE's preconditioner as it is.
