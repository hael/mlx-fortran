# Quickstart for Fortran programmers

Start with the [first program](../../README.md#a-first-program) and
[build and run it](../../README.md#getting-started). It multiplies two small matrices,
negates the product, and applies the exponential to each element. You can keep Fortran's
column-major arrays, one-based indices and intrinsic names.

## From a Fortran array to a result

In [the example](../../test/consumer/mlxf_example_first.f90), `x` and `y` are ordinary
`real(real32)` arrays of shapes `(2, 3)` and `(3, 2)`. The program imports `mlx_array`,
`matmul`, `exp` and the transfer routines from `mlxf`. It uses three `mlx_array` handles
and an allocatable Fortran matrix `z` for the result.

<!-- example: test/consumer/mlxf_example_first.f90 -->
```fortran
a = mlx_from(x) ! a copy in MLX, still a (2, 3) array in Fortran's view
b = mlx_from(y)
c = exp(-matmul(a, b)) ! a lazy graph: nothing is computed yet
call mlx_to_alloc(z, c, status=status) ! evaluates on the default device, then copies into z
if( status /= 0 )then
    write(*,'(a)') 'mlxf_example_first: '//mlx_last_error()
    error stop 1
endif
```

1. **Copy the inputs.** `mlx_from` copies the values into MLX. You can reuse `x` and `y` immediately.
2. **Describe the calculation.** The assignment to `c` records the operations as a graph.
   Its shape is already `(2, 2)`. MLX normally uses the GPU when available.
3. **Get the values.** `mlx_to_alloc` evaluates the graph, waits for it, and copies the result into
   a newly allocated `z`. To evaluate while keeping the result in MLX, use `call mlx_eval(c, status=status)`.
4. **Check the status before using the result.** Zero means success. On failure, read
   `mlx_last_error()` immediately. The example stops there. Your program can handle the failure
   and continue. A failed `mlx_to_alloc` leaves `z` unchanged.

The two columns of `z` should each be about `[0.637628, 0.548812]`. The example checks the
answer against Fortran's own calculation. For larger loops, [choose where to evaluate](time.md)
so you can group work without keeping an unbounded graph alive.

For an existing application, see [installing and linking](use_installed.md#install-and-link),
the [API reference](../reference/api_reference.md) and the [binding contract](../reference/binding_contract.md).
The tables below explain where MLX arithmetic differs from Fortran and which errors a caller can handle.

## Dtypes and results

Each row is asserted by its block `! D<n>` of
[`test/consumer/mlxf_example_differences.f90`](../../test/consumer/mlxf_example_differences.f90), which prints
`D<n>: ok` (a failed row exits 1), or, for a stop, by a member of the guard group `object_contracts`
(`mlxf_test_exec expect_abort <member>`, which accepts only the library's `error stop 86`). The consumer check
(`scripts/check_install.sh`) runs the example against the installed package on the GPU (the float64 rows on the
CPU device) and on a CPU-only MLX; `a` and `b` are int32 arrays, `x` float32, `h` float16, `z` complex64, `d`
float64, `m` boolean.

| row | Fortran spelling | Fortran gives | mlxf gives | comparison | evidence |
| --- | --- | --- | --- | --- | --- |
| D1 | `a / b`, integer arrays | integer division, truncated: 7/2 = 3 | true division to float32: 3.5 | different | D1 |
| D2 | `mlx_floor_divide(a, b)` | (no intrinsic; `a/b` gives -7/2 = -3) | int32, floored: -4 | different | D2 |
| D3 | `matmul(a, b)`, integer matrices | an integer product | a stop: MLX multiplies inexact types only; convert with `mlx_astype` | different | `guard_matmul_integer` |
| D4 | `matmul(a, x)`, integer and real | promoted to real | promoted to float32 | same | D4 |
| D5 | `x + 0.1_real64` | real64 (mixed-kind expression) | float32: the scalar takes the array's kind | different | D5 |
| D6 | `h + 1.0` | (no half kind) | float16: the scalar is made in the half kind | (MLX's) | D6 |
| D7 | `a + 0.5_real64` | real64 | float32, whatever the real scalar's kind | different | D7 |
| D8 | `z + 1.0` | complex | complex64 | same | D8 |
| D9 | `real(d)`, `real(z)` | default real | float32, from every numeric kind | same | D9 |
| D10 | `cmplx(x, y)` | complex, components kept | complex64 `x + i*y`: exact for finite parts; an infinite `y` makes the real part NaN | different for non-finite | D10 |
| D11 | `sum(a)`, `count(m)`, `mlx_mean(a)` | integer, default integer, (no intrinsic) | int32, int32, float32 | same | D11 |
| D12 | `all(m)`, `maxloc(x)` | a logical scalar; default-integer subscripts | a rank-0 boolean array; one-based int32 subscripts of the first maximum | different (an array) | D12 |
| D13 | `mlx_round(x)` against `nint(x)` | halves away from zero: 0.5 to 1, 2.5 to 3 | halves to even: 0.5 to 0, 2.5 to 2 | different | D13 |
| D14 | `modulo(a, b)` | the divisor's sign | the divisor's sign | same | D14 |
| D15 | a float64 operation with the GPU as default device | real64 arithmetic | a stop on either GPU backend | different | `guard_float64_on_gpu` |
| D16 | `exp(d)` on the CPU device | real64 accuracy | float64 result with double precision on MLX 0.32.5 | same on the pinned version | D16 (dtype), [precision test](../../src/core/ops/mlxf_ops_tester.f90) |
| D17 | `mlx_take(x, idx)` with an index 0 | out of bounds (undefined, or a runtime check) | unchecked: 0 wraps to the last element; check untrusted indices with `mlx_check_indices`, and limit indices computed in a graph with `mlx_clamp_indices` | different | D17 |
| D18 | `x > 1.5` | a logical array | a boolean array; copied out as `logical(c_bool)` | same | D18 |
| D19 | `matmul(a3, b3)`, `transpose(a3)` of rank 3 | not allowed (rank 2 only) | batched over dimensions 3 and up | different | D19 |
| D20 | `call random_number(x)` against `mlx_random_uniform(shape, key=key)` | the processor's generator, its state hidden | float32, a function of the key and the shape: the same key gives the same sample; without a key MLX's global key, which `mlx_random_seed` sets and each draw advances | different | D20 |
| D21 | `a + 1`, `2 * x`, an integer array or a real one with a default integer | integer arithmetic; a real result | the scalar takes the array's kind: int32 + 1 is int32 (exact, never through real32), 2 * float32 stays float32, a boolean array with 1 gives int32; a value the array's integer kind cannot hold (int8 with 300, an unsigned kind with -1) stops instead of wrapping | same, and a stop where Fortran would overflow | D21 |
| D22 | `x + y` with shapes (3, 1) and (1, 4); `v + m` with shapes (3) and (3, 4) | not conformable: refused by the compiler or at run time | broadcast, the leading dimensions aligned: a (3, 4) array each time; assert the shape you expect (row S8) | different | D22 |

For D16, the consumer checks the result kind and a coarse numerical bound.
`test_unary_precision` checks `exp`, `sin` and `cos` against double-precision references
at a relative tolerance of `1e-12` on MLX 0.32.5. Other operations, including Fourier
transforms, have [different precision limits](../reference/binding_contract.md#storage-dtype-and-calculation-precision).

Scalars are weak in every binary operation that takes one (arithmetic, comparisons, `max`, `min`, `atan2`,
`modulo`, ...): a real64 literal never makes a float64 graph. Integer arrays with a real scalar give float32; with a
default-integer scalar (`k + 1`, `2 * k`, `k > 0`) they keep their kind, exactly (row D21).

## Limits of the present library, and what to write instead

The examples cover both devices with the [pinned libraries](set_up_dev.md#2-mlx-and-mlx-c).
The last column gives the safe spelling. Each row is a
block `! S<n>` of [`test/consumer/mlxf_example_user_safety.f90`](../../test/consumer/mlxf_example_user_safety.f90),
which the consumer check compiles and runs against the installed package.

| row | behavior and risks | recommended usage |
| --- | --- | --- |
| S1 | `mlx_mean`, `mlx_var` and `mlx_std` convert integer and boolean input to float32 before the arithmetic, so a large total no longer wraps; int64 and uint64 values beyond 2^24 are rounded to float32 first, so the statistics have float32's precision, not integer exactness | `mlx_mean(k)` directly |
| S2 | a save is written to a temporary file beside its destination and renamed over it only when complete: a refused or failed save (safetensors float64, GGUF other than int8, int16, int32, float16, float32, an evaluation or a write that fails) leaves the old file byte for byte; a symbolic link, a hard-linked file, a directory or another user's file is refused as destination | save over the checkpoint; the promise covers a save that returns a failure, not a crash or a power loss (nothing is flushed to disk with fsync), after which a hidden temporary file may remain |
| S3 | an index outside 1 through the extent is not checked by the operations: `mlx_take` of index 6 from five values returns 0 with status 0; on the CPU device a far index (1000000) returns another value or ends the process, and so may a negative one; index 0 wraps to the last element (row D17) | `call mlx_check_indices(ix, extent, status)` once on untrusted indices, before they reach a graph (never inside a compiled callback); indices computed inside a graph or a compiled callback are limited with `call mlx_clamp_indices(ix, extent, k, in_range)`, which evaluates nothing and says whether any index was out; see the [index checks](../reference/binding_contract.md#checking-indices-before-building-a-graph) for each operation |
| S4 | a function result inside an array constructor of handles, `[a, exp(b)]` or `[a, b*2.0]`, and a function result assigned to a whole array of handles, `v = exp(a)`, are never finalized by gfortran: 1000 rounds keep 1000 handles and 250 MiB alive, silently | name the result first (`t = exp(b)`, then `[a, t]`); assign arrays of handles element by element; run the installed `share/mlxf/check_consumer.py` on your sources, or `mlxf_check_lifetime(<target>)` in CMake, which reports these forms with their line (and lists what it cannot see) |
| S5 | a loop that never evaluates keeps every step and every scalar operand alive: `a = a*0.999 + 0.001` evaluates after 100000 steps and stops while it is built at 300000 on an M5 Ultra's GPU (`[metal::malloc] Resource limit (499000) exceeded`) | evaluate at a batch boundary (`call mlx_eval(t)` every 1000 steps); the limit depends on the machine and the graph, so never rely on a count |
| S6 | a reduction is a rank-0 array, not a Fortran logical: `if( all(a > 0.) )` does not compile | `call mlx_item(all(x > 0.), positive, status=status)`, then test `positive` |
| S7 | `norm2` and `mlx_mean` of floating and complex arrays scale by the largest magnitude before they sum, so two float32 values of 1e20 (or 1e-30) have a finite, nonzero norm and two of 2e38 a finite mean (MLX alone gave infinity, 0 and infinity); `maxval` and `minval` of an empty extent return Fortran's `-huge` and `huge` (for integers -huge-1 and huge) in the operand's kind, where they stopped | `norm2(x)`, `mlx_mean(x)` and `maxval(x)` directly; the gradient of `norm2` at zero is not finite, as for any Euclidean norm |
| S8 | arrays of different shapes are not refused: `x + y` with shapes (3, 1) and (1, 4) is a (3, 4) array, and so is a (3) array with a (3, 4) one (row D22), so a shape slip goes on silently | assert the shape you expect before using a result: `if( any(c%shape() /= [3, 4]) ) error stop ...` |
| S9 | a gradient through `merge` is NaN where the branch not taken is not finite: the gradient of `sum(merge(log(x), 0., x > 0.))` at an element x = 0 is NaN on every device, although the value is finite | mask the argument too, `log(merge(x, 1., x > 0.))`, whose gradient there is 0 |

A library built against one MLX stops at its first call in a process that loads another, naming both versions
(`mlxf_build_description()` gives the one built against): rebuild it against the MLX in use.

Validate inputs before building a graph (S3) and place float64 work on the CPU device (D15).
A later `status` cannot catch an error in an unchecked operator. For uploads that could exceed the
allocator's maximum buffer, use `call mlx_from_checked(x, a, status)`. A refusal returns a nonzero
status and leaves `a` unchanged.

Integer statistics need no conversion.

<!-- example: test/consumer/mlxf_example_user_safety.f90 -->
```fortran
raw = 2000000000
k = mlx_from(raw)
m = mlx_mean(k)
```

Check untrusted indices once, before passing them to an operation.

<!-- example: test/consumer/mlxf_example_user_safety.f90 -->
```fortran
ix = mlx_from([2, 1])
call mlx_check_indices(ix, 2, status)
if( status /= 0 ) error stop 'mlxf_example_user_safety: S3 '//mlx_last_error()
t = mlx_take(x, ix)
```

Name a function result before adding it to a list. Fill a handle array one element at a time.

<!-- example: test/consumer/mlxf_example_user_safety.f90 -->
```fortran
t = exp(x)
c = mlx_concatenate([x, t])
do i = 1, 2
    v(i) = exp(x)
end do
```

## Obligations and what is enforced

| | the caller's obligation | what the library enforces at run time |
| --- | --- | --- |
| threads | build and evaluate graphs from one thread | with `USE_OPENMP=ON` (the default) every call from a thread of an OpenMP parallel region other than the program's initial thread, at any level, stops (the initial thread may call inside a region); another host thread (pthreads, GCD, a C++ caller) is not detected, nor anything with `USE_OPENMP=OFF` |
| the error handler | leave mlx-c's error handler to the library | its first call replaces mlx-c's process-wide handler with one that records MLX's messages for `mlx_last_error()`; a host that installs its own afterwards receives the messages itself (the statuses still fail, `mlx_last_error()` is then empty); one that restores mlx-c's default makes an MLX error print and `exit(-1)` |
| errors | treat a stop as a program error; check the status of what can fail at run time | Unchecked failures stop with `error stop 86`. [Checked calls](../reference/binding_contract.md#stops-and-checked-calls) return a nonzero status and leave the message in `mlx_last_error()` when you pass `status`. |
| callbacks | a callback of `mlx_function` returns a status and never stops | the library turns a missing or stale output into a failure; it cannot intercept a `stop` in the callback |
| memory | size work from `mlx_peak_memory()` and a budget | Unified memory can page when oversubscribed. CUDA processes share the card's memory. See [memory limits](../reference/binding_contract.md#measuring-and-limiting-memory). |
| `mlx_view` | the owner is a named variable: `w = exp(a)`, then `call mlx_view(w, p)`; `p` is valid until `w` changes and is never written through | a refused view leaves `p` disassociated; a view of an expression, `call mlx_view(exp(a), p)`, dangles at the end of the statement and is not detected |
| `mlx_alloc` | write through `view` only until the array is first passed to any library procedure | Check `zero_copy` to see whether MLX accepted the original buffer. On CUDA expect a copy. Later writes are undetected. |
| devices | choose the device; float64 on the CPU only | A Metal or CUDA build needs a visible GPU even to allocate on the CPU. A CPU-only build works without one. See [device selection](../reference/binding_contract.md#selecting-a-device). |
| precision | `MLX_ENABLE_TF32=0` in the environment for full float32 matrix products | the library never changes it; `mlxf_runtime_description()` reports it |
| kernel start-up on CUDA | a program that starts many processes names a private directory first: `call mlx_set_kernel_cache_dir(dir, status=st)` | The pinned CUDA build can reuse [compiled kernels](../reference/binding_contract.md#the-compiled-kernel-cache-on-cuda) across processes. Name the directory before other library calls. On Metal the call does nothing. |

A program tells the sessions apart with `mlx_metal_is_available()`, `mlx_cuda_is_available()` and
`mlx_device_count`, as [`test/consumer/mlxf_example_errors.f90`](../../test/consumer/mlxf_example_errors.f90) does:

<!-- example: test/consumer/mlxf_example_errors.f90 -->
```fortran
gpu_backend = mlx_metal_is_available()
if( mlx_cuda_is_available() ) gpu_backend = .true.
if( mlx_device_count(MLX_DEVICES%gpu) > 0 )then
    write(*,'(a)') 'session: a GPU (Metal or CUDA); both devices allocate'
    call mlx_set_default_device(MLX_DEVICES%gpu)
else if( trim(arg) == 'require-gpu' )then
    error stop 'mlxf_example_errors: require-gpu, and no GPU device in this session'
else if( .not. gpu_backend )then
    write(*,'(a)') 'session: a CPU-only MLX; the CPU device allocates'
    call mlx_set_default_device(MLX_DEVICES%cpu)
else
    write(*,'(a)') 'SKIP: mlxf_example_errors: Metal or CUDA without a GPU (headless, sandboxed, virtual, none '//&
        &'visible); MLX cannot allocate'
    stop
endif
```

The same program shows a refused copy reported through `status` and `mlx_last_error()`, and the named owner
of a view. Its procedure `gpu_usable` answers, once and at the start, whether this process can use the GPU and
whether its driver compiles a custom kernel, with checked calls only (a device opens, it can be selected, it takes
an upload and evaluates a small product, a small kernel runs): a program that has a CPU route calls it, and prints
its reason when the answer is no.

## When results look wrong or work runs slowly

- `mlx_last_error_class()` identifies the kind of the last failure using `MLX_ERROR_CLASSES`.
- `mlx_print(a)` shows values in Fortran order for every dtype. Use `mlx_slice(a, dim, lower, upper)`
  to inspect a smaller section.
- `mlx_built_since_eval()` counts arrays built since the last evaluation. Set a limit with
  `mlx_set_build_limit(n)` to catch loops that forget to evaluate.
- The [timing guide](time.md) shows how to measure a computation that runs later than it is written.
