# 0. Fortran's view of MLX's arrays

MLX stores an array in row-major order and counts its axes, indices and positions from 0. A Fortran
program stores its arrays column-major and counts from 1. mlx-fortran keeps the Fortran view everywhere a
user writes code and does the translation itself, inside the graph, so that a Fortran program never writes a
C-order shape or a 0-based index. This page explains the one idea that makes the translation cheap, then
what follows from it for dimensions, indices, matrices, kinds and Fourier transforms.

## One idea: the same bytes, the shape reversed

A Fortran array of shape (n1, ..., nr) and an MLX array of shape [nr, ..., n1] are the same bytes in the same
order. Column-major order of a shape is row-major order of the reversed shape. So `mlx_from` of a (3, 5)
array hands MLX the buffer as it is, MLX sees shape [5, 3], and `a%shape()` reports (3, 5) back. Nothing is
transposed and nothing is copied for the sake of order.

Everything else is bookkeeping on that identity:

- **Dimensions.** Fortran dimension d is MLX axis r − d. An operation along dimension 1 runs along MLX's
  last, contiguous axis, which is where MLX's kernels are fastest, and where a Fortran programmer expects the
  fast index to be.
- **Element order.** MLX's row-major order of the reversed shape is Fortran's array element order. A
  function that MLX applies to a flattened array when given no axis (a sort, a scan, a concatenation,
  `flatten`) therefore acts on the elements in Fortran's order and returns a rank-1 array.
- **Broadcasting** aligns leading Fortran dimensions: to broadcast along dimension 3 an operand has shape
  (1, 1, n). This is MLX's trailing-axis rule seen through the reversal.
- **`reshape`** has Fortran's column-major meaning, for the same reason.

## Matrices

A Fortran matrix in dimensions 1 and 2 is, to MLX, its transpose. Matrix-valued functions are translated so
that the words mean what they mean in Fortran:

- `matmul(a, b)` has Fortran semantics on dimensions 1 and 2 and is batched over dimensions 3 and up. MLX sees the
  Fortran matrices A and B as Aᵀ and Bᵀ, so the wrapper calls MLX's product with the operands exchanged:
  Bᵀ·Aᵀ = (A·B)ᵀ, which over the same bytes is the Fortran product A·B. No transpose is materialized.
- `transpose(a)` swaps dimensions 1 and 2 as a view, without a copy.
- "Lower", "upper" and a diagonal's number keep Fortran's meaning: diagonal k > 0 holds the elements
  (i, i + k), above the main diagonal. `mlx_tril(a, k)` therefore calls MLX's upper triangle with −k, and so on.

## Indices and positions

Index values and positions are 1-based in arguments (gathers, scatters, slice bounds, partition points, split
positions) and in results (`minloc`, `maxloc`, `mlx_argsort`, `mlx_argpartition`, categorical draws and
permutations). The wrapper shifts them by one inside the graph and casts index results to int32, so the shift
costs one element-wise node and no host work. Slices take inclusive bounds from 1.

The one place where MLX's view shows through is the source of a custom GPU kernel, which indexes MLX's
row-major, 0-based buffer ([page 4](04_compilation_and_kernels.md) says how a Fortran array reads there).

## Kinds and scalars

| Fortran | MLX | where it computes |
| --- | --- | --- |
| `real(real32)` | float32 | both devices |
| `real(real64)` | float64 | the CPU device only; Apple GPUs have no float64 |
| `complex(real32)` | complex64 | both devices |
| int8 to int64, `logical(c_bool)` | the same | both devices |
| (no Fortran kind) | float16, bfloat16, unsigned integers | both devices; converted with `mlx_astype` before a transfer |

Nothing converts silently, with one exception chosen on purpose: **scalar operands are weak.** A Fortran
scalar takes the array's kind when the array is real or complex: `x + 0.1_real64` with a float32 `x` stays
float32. Without this rule a double literal in an expression would turn a GPU graph into a float64 graph,
which the GPU cannot run. Integer scalars with integer arrays are made in the array's kind exactly (never
through float32), and a value the kind cannot hold stops instead of wrapping.

Where MLX's arithmetic differs from Fortran's (integer division is true division, rounding is half to even,
an index 0 wraps to the last element), the library does not hide it; the
[quickstart](../guides/quickstart.md) lists every such difference with the program that proves it.

## Fourier transforms

The transforms follow MLX's sign and scale conventions and Fortran's layout:

- **Sign and scale.** By default the forward transform has a negative exponent and no scale, and the inverse a
  positive exponent and the scale 1/n. A `norm` argument moves the scale to the forward transform or splits
  it as 1/√n.
- **The halved dimension of a real transform is the first one listed** (dimension 1 by default). A real
  (n1, n2, n3) array has the complex (n1/2 + 1, n2, n3) spectrum, as FFTW's Fortran interface has it, where C
  and NumPy halve the last axis. Since dimension 1 is MLX's last axis, the default needs no reordering; for
  another choice the wrapper passes the halved dimension last, where MLX halves.
- **The inverse real transform reads a half spectrum.** The imaginary parts of the zero and Nyquist planes
  along the halved dimension do not enter, as for any real-to-complex pair.
- **Shifts and frequencies** have Fortran's indexing: `mlx_fftshift` puts the zero frequency at element
  extent/2 + 1, which is Fortran's `cshift(a, -(extent/2), dim)`.

This layout is what makes the reconstruction of [page 9](09_pcg_reconstruction.md) possible without a
permutation: the padded spectrum of the cryo-EM code SIMPLE (`(M/2 + 1, M, M)`, dimension 1 halved) is
exactly what `mlx_rfftn` returns, so the device's spectra, SIMPLE's arrays and the double-precision reference
pass between each other as they are.

**Precision of the transforms.** MLX computes every transform in float32 or complex64, on the CPU device too,
even for float64 input. The tests judge each transform by its largest error relative to the largest magnitude
of the result against a direct double-precision DFT, and hold it to 4 float32 epsilons (4.18 and 4.02 for the
two- and n-dimensional inverse real transforms). An element near a zero of a spectrum carries the rounding of
the whole transform, which is why the measure is relative to the largest value and not to the element.

## Random numbers

MLX's generator is counter-based: a sample is a function of a key and of the sample's shape and nothing else.
A sample of Fortran shape (n1, ..., nr) is MLX's sample of shape [nr, ..., n1] for the same key, read in array
element order, so a (4, 3) and a (12) sample of one key hold the same twelve values in the same order.
Categorical draws and permutations are 1-based. With a key, every sampler is deterministic on either device
and in every build.

## Where to read the rules in full

The [binding contract](../reference/binding_contract.md#2-memory-order-indices-and-positions) explains
the array conventions. The [API reference](../reference/api_reference.md) lists every public signature.
