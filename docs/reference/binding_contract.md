# Binding contract

This is the contract for programs that use `mlxf`. It describes how Fortran arrays
map to MLX, when work runs, which objects own storage, and how failures reach the
caller. Start with the [quickstart](../guides/quickstart.md) for examples or use the
[API reference](api_reference.md) to look up a procedure.

Contributors changing the binding start from the [binding skill](../../.github/skills/mlxf-binding/SKILL.md);
the design decisions behind it are kept in the maintainers' record (the `AI_notes` folder).

## 1. Layers

Use `use mlxf` in application code. The package installs `mlxf.mod`, which exposes
the public `mlx_*` names, intrinsic generics, and constants. It keeps the C handles,
registry, and generated interfaces private to the library.

| Layer | Responsibility |
| --- | --- |
| `build/gen/` | Generate `mlxc_*` types and interfaces from the mlx-c headers selected for the build. |
| `src/defs/` | Define shared constants such as `MLXF_HARD_ERROR_STATUS`, `MLX_DEVICES`, and `MLX_DTYPES`. |
| `src/core/` | Implement Fortran ownership, data movement, error handling, and operation wrappers. |
| `src/core/mlxf.f90` | Re-export the public Fortran API. |

### Generating the C interfaces

The generated handle types are `bind(c)` records that contain one `type(c_ptr) :: ctx`.
Value structs and `MLXC_*` enumerators also come from the headers. The types share
one module because the C headers refer to each other's types. Interfaces are
grouped by header. A C name beginning with `_mlx_` gets the prefix `mlxc_internal_`.

The generator skips variadic functions, float16 and bfloat16 entry points, and
functions that take `mlx_io_vtable`. An unmapped C type makes it exit with status 2.
The build compares the generated and skipped names with the independent prototype
list in `scripts/list_mlxc_prototypes.py`. The static gate checks that `mlxf` exposes no
`mlxc_` name.

### Writing a wrapper

- Keep `mlx_array` and its ownership procedures in one module family. The parent
  declares the type and interfaces. Submodules contain the implementations and
  their local helpers. Use module procedures for stateless operations and constants
  for named codes.
- Reuse the helper for the C signature. For example, `mlxf_unary(r, f, a, proc)`
  accepts the generated procedure `f` for a one-input operation on a stream.
  Add a helper when a new signature class needs one.
- Use at most five dummy arguments. Pass additional inputs in a spec type that
  can be validated once. The arity rule exempts interfaces fixed by C and mirrored
  procedures covered by the toy-example policy of the maintainers' record.
- Pass lists as arrays of handles. Build the list element by element or use a
  constructor of variables, such as `[a, b]`.
- Add public wrappers when a pipeline, a related test, or an entry in
  `scripts/mlxc_parity.txt` establishes the need.

## 2. Memory order, indices and positions

A Fortran array of shape `(n1, ..., nr)` has MLX shape `[nr, ..., n1]` over the
same bytes. For example, MLX sees a Fortran `(3, 5)` array as `[5, 3]`, and
`a%shape()` returns `[3, 5]`. Fortran dimension `d` becomes MLX axis `r - d`.
Dimension 1 is contiguous.

- Broadcasting aligns leading Fortran dimensions. To broadcast a vector along
  dimension 3, give it shape `(1, 1, n)`. Reshape and flattening follow Fortran
  array element order. With no axis, operations such as sorting and scanning
  return a rank-1 array in that order.
- Matrix operations use dimensions 1 and 2. Later dimensions are batches.
  The wrapper reverses the operands of `matmul` to account for the transposed
  view in MLX. `transpose` swaps dimensions 1 and 2 without a copy.
  For `mlx_permute(a, order)`, result dimension `i` comes from `order(i)`.
- Lower and upper triangles have their Fortran meaning. Positive diagonal
  `k` contains `(i, i+k)`. The wrappers swap MLX's upper and lower calls and
  negate the diagonal offset where required. `mlx_tri` adds a transpose view.
  `mlx_diagonal` and `mlx_trace` default to dimensions 1 and 2.

### Positions start at one

Slice bounds, indices, partition positions, and split positions are one-based.
Slice endpoints are inclusive. The wrappers shift index values inside the
graph and return indices as int32. `minloc` and `maxloc` translate a flattened
MLX position back to Fortran subscripts. See section 10 for bounds checking.

The `mlx_as_strided` offset counts skipped elements, and its strides count
elements per Fortran dimension. In custom kernel source, use MLX's zero-based,
row-major layout. The source receives the reversed shape (section 12).

## 3. Lifetime

Assignment of an `mlx_array` shares the underlying object. Defined assignment
retains it. `kill` and finalization release it, and the last release frees it.
The registry pairs each C address with a serial number and reference count.
After the thread check, operations validate the address and serial before
calling mlx-c. The serial also detects reuse of an old address. `mlx_view` and
`mlx_to` use mlx-c 0.8.0's internal `_mlx_array_is_row_contiguous` query.

A declared and unassigned handle is empty. You can assign it, kill it, or let
it go out of scope. Assigning it over a live handle releases the old object.
Using an empty handle as an operand stops. Use `mlx_is_live(a)` to check one
handle and `mlx_live_count()` to check the number of live objects.

### Supported copies

Plain handle assignment, including `a = a`, is supported. So are function
results in expressions or as arguments, `intent(out)` dummies, constructors
of variables such as `[a, b]`, assignment from a variable to a handle array,
element-by-element assignment, and assignment between derived types with
plain handle components. Handles can leave scope normally.

### Unsupported copies

GNU Fortran 16.2 and earlier can bypass defined assignment or finalization
in the following forms. A bitwise copy that outlives its counted owners is
stale. Its next use stops before reaching MLX, and its finalization cannot
free the object twice. In cases 3 and 4, the missing finalization leaks a
reference. The symptom is a growing `mlx_live_count()`.

| Case | Avoid | Use instead |
| --- | --- | --- |
| 1 | Intrinsic assignment of a derived type with an allocatable handle component. | Define assignment for the containing type and copy each handle explicitly. |
| 2 | `allocate(source=)`, `mold=`, and array intrinsics such as `pack`, `reshape`, or `merge` on handles. | Allocate the destination and fill it with defined assignment. Apply array operations to the data inside a handle. |
| 3 | Function results or expressions in a handle constructor, such as `[mlx_from(x), exp(a)]` or `[a*2.0, b]`. | Assign the results to named variables first. |
| 4 | Assignment of a function result to a whole array or section of handles. | Assign from a named variable or element by element. |
| 5 | Intrinsic self-assignment of a derived type containing handles. | Avoid the self-assignment. It can release components before copying them. |
| 6 | Overlapping handle sections, such as `v(2:3) = v(1:2)`. | Copy in a safe element order or use a second array. |

The maintainers' record keeps a reproducer for each such compiler defect. The repository
checks constructors with the `ctorcall` and `ctorexpr` rules.

### Checking a consumer

The package installs `<prefix>/share/mlxf/check_consumer.py` and its analysis
module. Run `check_consumer.py FILE...` to report unsafe forms with their
locations and suggested replacements. A finding exits with status 1.
`--rules` describes the analysis and `--self-test` runs its fixtures.

In a CMake consumer, `mlxf_check_lifetime(<target>)` runs the checker before
compilation. If Python 3.7 or newer is unavailable, it warns and skips the check.

| unsupported form | rule | detected |
| --- | --- | --- |
| 3: a function result in a constructor, `[a, mlx_from(x)]`, a renamed import `[a, f(x)]` | `ctorcall` | yes, for names imported from `mlxf` |
| 3: an expression of handles in a constructor, `[a*2.0, b]`, `[exp(a), b]`, `[e(a), b]` | `ctorexpr` | yes, for handles the file declares, each name by its scope |
| 4: a function result assigned to a whole array or a section of handles, `v = exp(a)` | `wholefunc` | yes, for arrays declared in scope |
| 1: an allocatable handle component in a type without a defined assignment | `alloccomp` | yes, at the type's definition |
| 2: `allocate(source=)` and `mold=` of a handle; array intrinsics on arrays of handles | `allocsrc`, `arrayintr` | yes, for names declared in scope |
| 5: intrinsic self-assignment `w = w` of a type holding handles | `selfassign` | yes, for types the file defines |
| 6: an overlapping section assignment `v(2:3) = v(1:2)` | `overlap` | yes, same array on both sides |
| a borrowed view of an expression, `call mlx_view(exp(a), p)` | `viewexpr` | yes |
| handles, types or functions of another file; aliasing (pointers, associate, dummies); macros and inactive preprocessor branches (read as written); fixed form; OpenMP private copies | | not detected |

The checker works on the source files it receives. Use `mlx_live_count()`
at runtime to check a loop for leaks. `check_tree.sh` exercises the checker
with safe forms and deliberate violations. `check_install.sh` checks the
installed copy both directly and through `mlxf_check_lifetime`.

### Assignment with allocatable handle components

Define type-bound assignment and use defined assignment for each handle.

  ```fortran
  type :: holder
      type(mlx_array), allocatable :: s
      type(mlx_array), allocatable :: arr(:)
    contains
      procedure, private :: holder_assign
      generic            :: assignment(=) => holder_assign
  end type holder

  impure elemental subroutine holder_assign( lhs, rhs )
      class(holder), intent(inout) :: lhs
      class(holder), intent(in)    :: rhs
      integer :: i
      if( allocated(rhs%s) )then
          if( .not. allocated(lhs%s) ) allocate(lhs%s)
          lhs%s = rhs%s
      else if( allocated(lhs%s) )then
          deallocate(lhs%s)
      endif
      if( allocated(lhs%arr) .and. allocated(rhs%arr) )then
          if( size(lhs%arr) /= size(rhs%arr) ) deallocate(lhs%arr)
      endif
      if( allocated(rhs%arr) )then
          if( .not. allocated(lhs%arr) ) allocate(lhs%arr(size(rhs%arr)))
          do i = 1, size(rhs%arr)
              lhs%arr(i) = rhs%arr(i)
          end do
      else if( allocated(lhs%arr) )then
          deallocate(lhs%arr)
      endif
  end subroutine holder_assign
  ```

The `unit_array` leak gate runs 10,000 iterations of each supported form
per device and compares active memory, live objects, and stale releases.
`unit_core` checks the stale-handle diagnosis. A compiler fix that
produces a conforming result should also pass.

## 4. Data in and out

| Need | Procedure | What happens |
| --- | --- | --- |
| Import a Fortran value or array | `mlx_from(x)` | Copies the value. A strided actual can incur a compiler copy first. A zero-size array needs no source address. |
| Import it where the allocation may be refused | `mlx_from_checked(x, a, status)` | The same copy into `a`, with a status in place of the stop when MLX refuses the allocation (section 6). |
| Copy into an existing array | `mlx_to(y, a)` | Evaluates `a` and copies to `y` with the same kind and shape. A rank-1 buffer of the same size receives elements in Fortran order. |
| Allocate the destination | `mlx_to_alloc(y, a)` | Copies into a new allocation with the same kind, rank, and shape. Supports ranks 1 to 7. The destination changes only on success. |
| Read one element | `mlx_item(a, value[, status])` | Evaluates a size-one array of any rank and copies its value to a scalar of the same kind. |
| Borrow storage for reading | `mlx_view(a, p[, status])` | Evaluates `a` and associates `p` if the storage is contiguous in Fortran order and the kind and rank match. |
| Fill new storage directly | `mlx_alloc(shape, mold, view[, status, zero_copy])` | Returns an array and a temporary writable pointer into its storage. |

`mlx_from` accepts assumed-rank arrays. For an empty input, pass a named
zero-size array, for example `x` declared as `real(real32) :: x(0)`.
Some GNU Fortran versions pass an empty array constructor to an assumed-rank
dummy with an unknown extent. The library
refuses unknown extents, including those of assumed-size actual arguments.

`mlx_to` makes a strided input contiguous before copying. A same-size destination
with a different shape is allowed only for the rank-1 form. This prevents an
accidental reinterpretation when, for example, copying a transposed matrix.

### Pointer lifetime

Borrow from a named owner. For example, assign `w = exp(a)` and then call
`mlx_view(w, p)`. Borrowing directly from `exp(a)` would leave the pointer
dangling at the end of the statement.

A view is read-only. It expires when the owner is assigned, killed, or leaves
scope. It survives unrelated evaluations. A refused view or allocation
disassociates the pointer, including for a pointer above rank 7.

The pointer from `mlx_alloc` is writable until the array is first passed to a
library procedure. After that, a lazy graph may read the storage at any later
evaluation. The allocation uses page-aligned host memory in whole 16 KiB pages.
`zero_copy` reports whether MLX accepted the buffer directly. If MLX copies it,
the returned pointer refers to the copy. The library checks that the byte
count fits `c_size_t` and coordinates cleanup with MLX's deleter.

### Transfers on CUDA

The lifetime rules are the same on a discrete GPU. Host access to a buffer
resident in GPU memory can transfer it to managed or pinned host memory.
`mlx_from` and the copying form of `mlx_alloc` move data in the other direction.
For CUDA, expect `zero_copy=.false.` from `mlx_alloc`. A pointer view can therefore
avoid a Fortran-side copy and still incur a device transfer.

## 5. Kinds and scalars

### Transfer kinds

| Fortran kind | MLX dtype |
| --- | --- |
| `real(real32)`, `real(real64)` | float32, float64 (CPU device only) |
| `complex(real32)` | complex64 |
| `integer(int8)`, `integer(int16)`, `integer(int32)`, `integer(int64)` | int8, int16, int32, int64 |
| `logical(c_bool)` | bool |

The table covers `mlx_from`, `mlx_from_checked`, `mlx_to`, `mlx_to_alloc`, `mlx_view`, `mlx_alloc`,
and `mlx_item`. `a%kind()` returns a member of `MLX_DTYPES`. MLX also supports
uint8 through uint64, float16, and bfloat16 in graphs. Convert those dtypes with
`mlx_astype` before transferring to Fortran. `complex(real64)` has no transfer specific.

### Scalar operands

Real32 and real64 scalars are supported by the arithmetic and comparison
operators, `max`, `min`, `atan2`, `modulo`, `mlx_logaddexp`,
`mlx_floor_divide`, and the bounds of `mlx_clip`. Use the Fortran argument
order. With a real or complex array, the scalar takes the array's dtype.
Float16 and bfloat16 scalars round through float32. Widening a real32 scalar
for a float64 array preserves the scalar's original rounding. A real scalar
with an integer or boolean array produces float32.

The arithmetic and comparison operators also accept default-integer
scalars. With an integer array the scalar is converted directly to its
signed or unsigned dtype, so `k == 16777217` is exact for an int64 `k`.
A scalar outside the dtype's range stops with error 86. Integer division
still returns float32, and negative integer exponents follow MLX.
For a real or complex array, an integer scalar also takes the array's dtype.
For a boolean array it promotes the operation to int32. Other integer scalar
kinds require an explicit conversion or an array operand.

`iand`, `ior`, and `ieor` accept a default-integer scalar on either side.
`shiftl` and `mlx_right_shift` accept one as the shift count. The scalar
takes the array's integer dtype.

### Storage dtype and calculation precision

On MLX 0.32.5 the CPU tests check float64 `exp`, `sin` and `cos` against double-precision
references with a relative tolerance of `1e-12`. These operations rounded through
float32 on 0.32.4. See [upstream PR 4789](https://github.com/ml-explore/mlx/pull/4789).
CPU float64 `sqrt` meets the bound `1e-12 * max(1, abs(sqrt(x)))`.

A float64 input alone does not guarantee double-precision arithmetic. FFTs use
float32 or complex64 (section 10). MLX 0.32.4 also used float32 arithmetic for
`erf`, `mlx_erfinv`, `mlx_sigmoid`, `mlx_logaddexp`, `mlx_logsumexp`,
`mlx_logcumsumexp`, `mlx_softmax` and the fused layers in section 15.
The tests use float32 bounds for these operations.

In MLX 0.32.4, Metal float32 `mlx_expm1` loses accuracy as its argument grows.
The error divided by `max(1, abs(expm1(x)))` was about 20 float32 epsilons
at 0.5 and 168 at 10, compared with less than one on the CPU. Use the CPU
if that GPU error exceeds your accuracy budget. The fix in MLX 0.32.5
was verified on M2 Ultra and M3 Pro. Both versions passed this check on CUDA. [Upstream PR 4780](https://github.com/ml-explore/mlx/pull/4780)

Building a float64 operation on the GPU stops. Use the CPU device for float64
and check the operation's precision at your MLX version.

## 6. Errors

### Stops and checked calls

The library installs an mlx-c handler that saves the message and returns.
An unchecked failure stops with `mlxf: <procedure>: <message>` and exit
status `MLXF_HARD_ERROR_STATUS` (86). Every C++ callback entry, including
a deleter or closure trampoline, reports errors by returning. This also
applies to temporary allocations and handle imports and exports in a
trampoline.

Checked calls take a default-integer `status`. Most make it optional.
`mlx_from_checked` and `mlx_check_indices` require it. A return value
of zero means success. A nonzero value leaves a message in `mlx_last_error()`.
Omitting an optional `status` requests a stop on failure. Use the API reference to find
the checked forms, including evaluation, transfers, file I/O, distributed
operations, and the `apply` methods for closures and custom kernels.

`mlx_to_alloc` validates the kind and rank, allocates and fills a temporary,
then moves it into the destination. If the call returns a failure status,
the original destination retains its allocation and contents. Allow space
for both allocations during the copy.

### A checked form of graph construction

An error in an unchecked operator or function stops while the graph is being built.
A later evaluation cannot catch it. Uploads allocate storage immediately, so even
valid input can fail when MLX refuses an allocation. For example, Metal limits
each buffer to `max_buffer_length`, available through `mlx_device_info_size`,
and its allocator serves both devices. For an upload that can fail, use
`call mlx_from_checked(x, a, status)`. It takes every kind and rank `mlx_from` takes, and
`status` is required.

- On success `status` is zero and `a` holds what `a = mlx_from(x)` would hold,
  bit for bit. It builds one array and evaluates nothing. Like every checked
  procedure it counts that array and does not stop on the build limit
  (section 8).
- When MLX refuses the upload, `status` is nonzero, `a` keeps what it held (a
  fresh `a` stays empty), `x` is untouched, no array was built, and
  `mlx_last_error()` and `mlx_last_error_class()` describe the refusal: the
  allocator's message and `%memory`. MLX and the library stay usable.
- An empty `a` passed on to an operation stops, as every empty array does.
- A program error keeps stopping: an array of unknown size, a rank above 15, an
  extent above 2**31 - 1, a call from a worker thread of an OpenMP parallel region, and a session
  in which MLX cannot allocate at all (`mlx_device_count` tells beforehand).

Check each operation where a failure can occur. `mlx_set_default_device`
can report an absent GPU. A computed buffer beyond the maximum can fail at
evaluation. A custom kernel may also fail to compile when its result is first
evaluated. The limit set with `mlx_set_memory_limit` is a guideline.

### Error classes

`mlx_last_error_class()` classifies the same error as `mlx_last_error()`.
The next error replaces both values. A successful call leaves them unchanged.

| Member of `MLX_ERROR_CLASSES` | Value | Meaning |
| --- | --- | --- |
| `%none` | 0 | No error recorded. |
| `%mlx` | 1 | MLX reported an error without a more specific classification. |
| `%argument` | 2 | The library refused an operand, shape, kind, index, or handle. |
| `%memory` | 3 | Allocation failed or would exceed a device limit. |
| `%unsupported` | 4 | The device, MLX build, or file format lacks the requested capability. |
| `%file` | 5 | A file could not be read, written, or replaced. |
| `%callback` | 6 | A Fortran callback returned failure. |

MLX's messages carry no separate class. The library treats `[metal::malloc]`,
`[malloc] Unable to allocate` and CUDA's `failed: out of memory` as memory
errors. It recognizes mlx-c's `returned a non-zero value` as a callback error.
Other MLX messages, including unrecognized CUDA allocator errors, use `%mlx`.

The library rejects a device outside `MLX_DEVICES` or a dtype outside
`MLX_DTYPES` before passing it to mlx-c. An absent device or information key
returns -1 or an empty string with status zero. A failed MLX query returns
an error status.

### Build and runtime version

On the first entry, the library compares `mlx_runtime_version()` with the
version from the MLX headers used to build it. A text mismatch stops and asks
you to rebuild against the MLX in use. `mlxf_build_description()` reports the
header version. This detects changes such as a Homebrew upgrade that replaces
the shared library after build time. mlx-c has no corresponding runtime
version query for itself. The description ends with the commit the library's
source was at when it was built, and says so where its tree had uncommitted
edits or where no commit was recorded (an extracted archive).

The installed CMake package checks the mlx-c version and the attention declaration before linking.
It refuses a change between the ten- and eleven-argument forms, or an unknown declaration.
A moved installation also needs matching source and build records. A library replaced underneath
unchanged headers cannot be identified by these checks.

### Recovering after evaluation fails

Pass `status` to evaluation when the caller can handle a failure. After a
buffer exceeds Metal's maximum length, smaller work can still run in the
same process. The fast gate exercises this with a 1 GiB recovery evaluation,
and `unit_core suite=recovery_half` uses half the maximum buffer length.

Size batches using measured peak memory and a budget. Oversubscribed unified
memory can page instead of reporting an allocation error. A CUDA card has a
separate memory budget that is shared by processes, and MLX's default limit
of 95 percent is soft.

## 7. Devices, threads, precision

### Selecting a device

mlx-fortran supports Metal on Apple silicon, CUDA on Linux, and CPU-only MLX.
`mlx_metal_is_available()` and `mlx_cuda_is_available()` report which GPU backend
was compiled in. Check `mlx_device_count(MLX_DEVICES%gpu) > 0` to learn whether
the process can see a GPU. On CUDA the count follows `CUDA_VISIBLE_DEVICES`.

A Metal or CUDA build with zero visible GPUs cannot allocate arrays, including
on the CPU device. A CPU-only build uses heap memory and can run without a GPU.
CUDA builds need the NVIDIA driver library to run. CPU graph kernels can be
compiled at runtime with `g++` on `PATH` and cached under `TMPDIR`.

MLX normally defaults to the GPU when one is present. Call
`mlx_set_default_device(MLX_DEVICES%cpu)` or pass `MLX_DEVICES%gpu` to select the
device. Operations use the default stream of that device. See section 16 for
giving a device a different default stream. CPU-only operations such as
factorizations, solvers, multivariate normal draws, and file loads use the CPU
default stream even when the default device is the GPU.

### The submitting thread

Build and evaluate graphs from one thread, the program's initial thread. It
may call the library inside an OpenMP parallel region, where it is thread 0 of
every enclosing level, while the team's other threads do host work; a call
from any other thread of a team stops. The public entry check runs before
operand validation and covers inquiries and empty evaluation lists. On the
first call it also installs the error handler and checks the MLX version.

Assignment, `kill`, and finalization use the same thread guard when they touch
a live handle. Empty handles can be copied or released on any thread of a
parallel region. A live `firstprivate` handle is a bitwise copy and must stay
out of library calls and release paths there. GNU Fortran 16.2 drops such
private copies without finalizing them. If a compiler does finalize one, the
thread guard stops it on a worker thread before it changes the registry; on
the initial thread the copy's release is taken as the original's, and the
original is then a stale handle (section 3). OpenMP workers may use data that
was copied out of MLX before entering the region.

### Floating-point precision

Set `MLX_ENABLE_TF32=0` before launch to request full float32
matrix multiplication. This is the CTest setting. MLX's default permits reduced
precision on GPUs with matrix units. The setting concerns matrix products.
Other primitives have their own intermediate precision, described in section 5.

`mlxf_runtime_description()` reports the MLX version, default device, GPU
architecture, compiled CUDA targets and Metal NAX availability. An unavailable query gives
`unknown`, distinct from `[]` for no compiled CUDA targets or `false` for unavailable NAX.
Without an open Metal device the NAX field stays `unknown`. These fields describe capabilities
and do not select a kernel. The description ends with MLX's two environment variables,
`MLX_ENABLE_TF32` and `MLX_PTX_CACHE_DIR`, the directory of
[the kernel cache](#the-compiled-kernel-cache-on-cuda). MLX 0.32.5 adds C++ and Python runtime
overrides of the precision whose effective value is unavailable through mlx-c 0.8.0.

## 8. Evaluation and memory

### Evaluation boundaries

Operations build a lazy graph. The graph keeps the intermediates and scalar
operands it still needs. In a loop that repeatedly replaces an array with
an expression of itself, evaluate at a batch boundary to bound graph growth.
The number of steps that fit depends on the machine, MLX version, and graph.

- `mlx_eval(a)` or `mlx_eval(arrays)` evaluates the requested arrays.
- `mlx_async_eval` queues the requested work and returns. From the submitting
  thread, you can queue block n+1, copy out block n, then let the CPU use it.
- `mlx_synchronize()` waits on the current default stream of each available
  device type. Pass a stream handle to wait on a different stream (section 16).
- A transfer or view that needs the contents evaluates the array first.

### Counting graph construction

`mlx_built_since_eval()` returns an int64 count of arrays created since the
last successful submission by `mlx_eval`, `mlx_async_eval`, `mlx_to`,
`mlx_to_alloc`, `mlx_view`, `mlx_item`, `mlx_buffer_size`, or an array save.
An operator result counts, as does each scalar operand. For example,
`a = a*0.999 + 0.001` adds four. Released arrays still count and submitting
work on one graph restarts the count even if another graph is pending.

Call `mlx_set_build_limit(n[, previous])` to stop before an unchecked
operation builds array n+1. Use zero or less for the default unlimited
setting. Checked procedures and callback trampolines count their arrays
without stopping on the limit. Unchecked operators inside a callback can
still stop, so leave room for tracing. This control never submits an
evaluation.

### Measuring and limiting memory

| Need | Calls |
| --- | --- |
| Observe allocator usage | `mlx_active_memory`, `mlx_peak_memory`, `mlx_reset_peak_memory`, `mlx_cache_memory`. |
| Change allocator limits | `mlx_memory_limit`, `mlx_set_memory_limit`, `mlx_set_cache_limit`, `mlx_clear_cache`. |
| Control Metal residency | `mlx_set_wired_limit`. The default is zero. A request above the system limit is refused through `status`. On CUDA MLX 0.32.4 returns zero and leaves residency alone. |
| Measure an array | `a%nbytes()` reports element bytes and `a%itemsize()` gives bytes per element. `mlx_buffer_size(arrays[, status])` evaluates the arrays and measures their underlying buffers. |
| Query the device | `mlx_device_info_size` and `mlx_device_info_string`. Metal reports `max_buffer_length`, `memory_size`, and `architecture`. CUDA reports `total_memory`, `free_memory`, `architecture` as `sm_XY`, `uuid`, and `pci_bus_id`. |

The evaluation memory limit guides the MLX allocator. Cache limits govern
reusable buffers and wired limits govern residency. Budget application
allocations and other processes separately.
[Upstream memory contract](https://github.com/ml-explore/mlx/blob/v0.32.5/mlx/memory.h)

## 9. When to use a custom kernel

Start with ordinary operations or a compiled graph. Add a custom kernel for
a measured bottleneck. Use one spec with the two backend sources and retain
the graph form for comparison and for the CPU. See section 12.

## 10. Operations, matrices and Fourier transforms

See [index checks](#slicing-and-validating-indices) for external or computed
indices, [reductions](#reductions-and-scans) for accumulation behavior,
[matrix products](#matrix-products) for batched products, and
[Fourier transforms](#fourier-transforms) for normalization and layout.
Use the API reference for a particular signature.

### Basic arithmetic and array shape

- Elementwise arithmetic includes division and unary minus. **`/` is MLX's true division, not Fortran's:** two
  integer arrays divide to float32 (7 / 2 is 3.5), where Fortran truncates; `mlx_floor_divide(a,b)` keeps the
  integer kind and floors. Comparisons return boolean arrays, and
  `.and.`, `.or.`, `.not.` operate on those arrays. `max(a,b)` and `merge(tsource,fsource,mask)` broadcast
  with leading Fortran dimensions aligned. `exp`, `sqrt`, `real`, `aimag`, `conjg` and `mlx_astype(a,dtype)`
  operate elementwise. `real(a)` extracts the float32 real component of complex64 and converts other
  numeric arrays to default real (float32), including real64 input, as Fortran's intrinsic does;
  `cmplx(x,y)` combines two real arrays into complex64 through `x + i*y`. Fortran-style component
  construction is guaranteed for finite parts only: a non-finite imaginary part can introduce NaN into
  the real part through `0*y`. Use `mlx_from` of a host complex array when its non-finite components
  must be preserved.
- `reshape(a,shape)` traverses the input in Fortran order, including a strided input. `transpose` swaps
  dimensions 1 and 2 while preserving batch dimensions. `mlx_permute(a,order)` requires a permutation
  of 1 through rank. `mlx_concatenate(arrays[,dim])` takes a nonempty array of handles; without `dim` it
  joins the arrays' elements, each in array element order, into a rank-1 array.

### Slicing and validating indices

`mlx_slice(a, lower, upper[, stride])` takes an inclusive lower and upper bound
per dimension. Bounds run from 1 through the extent. Stride defaults to 1 and
can be negative, but cannot be zero. Bounds ordered opposite to the stride
give an empty slice. A dimension whose extent is zero is used whole.

Index-taking operations such as `mlx_take_along_dim` build a lazy graph.
They check rank and shape, but leave index values unchecked. For example,
Fortran index 0 can become MLX index -1 and select the last element.
Out-of-bounds behavior is undefined. Check external inputs before building
the graph. [Upstream indexing rules](https://ml-explore.github.io/mlx/build/html/usage/indexing.html)

### Checking indices before building a graph

`call mlx_check_indices(indices, extent, status)` checks for values from 1 to
`extent`. Use `call mlx_check_indices(indices, extent, size, status)` to check
slab starts from 1 to `extent - size + 1`, where `1 <= size <= extent`. List
forms take arrays of index handles, extents, and optional slab sizes, and
identify the first failing array. Indices can be any signed or unsigned
integer dtype and any shape. Extents are default integers.

The check evaluates the minimum and maximum in the array's own dtype, so it
waits for the device. Use it outside traced or compiled callbacks, then reuse
the accepted indices unchanged. Required `status` is 0 on success or 1 on
failure. An empty index array passes when the extent and slab parameters
are valid. A negative extent, an invalid slab size, a non-integer array, or
a value outside the range is refused. `mlx_last_error()` gives the reason
and the offending extremum when relevant.

Use `s = a%shape()` in these recipes.

| operation | check |
| --- | --- |
| `mlx_take(a,idx,dim)`, `mlx_take_along_dim`, `mlx_put_along_dim`, `mlx_scatter_add(a,idx,u,dim)` element form | `mlx_check_indices(idx, s(dim), status)` |
| `mlx_take(a,idx)` (positions in array element order) | `mlx_check_indices(idx, int(a%size()), status)`, for an `a` of at most `huge(1)` elements |
| `mlx_gather(a,idx,dim,slice_sizes)`, `mlx_scatter*(a,idx,u,dim)` | `mlx_check_indices(idx, s(dim), slice_sizes(dim), status)` (for a scatter, the slab's extent along `dim`, 1 for `mlx_scatter`'s `updates`) |
| `mlx_gather(a,list,dims,slice_sizes)`, `mlx_scatter*(a,list,u,dims)` | `mlx_check_indices(list, s(dims), slice_sizes(dims), status)` |
| `mlx_slice(a,start,dims,slice_sizes)`, `mlx_slice_update(a,u,start,dims)` (dynamic) | the starts per listed dimension: check the host values before `mlx_from`, or each start against `s(dims(k))` and `slice_sizes(dims(k))` |
| `mlx_gather_mm(a,b,lhs_indices,rhs_indices)` | each list against its operand's number of matrices, `product(s(3:))` |
| `mlx_segmented_mm(a,b,segments)` | both bounds of every segment against the inner extent `k` (a last bound below the first is an empty segment, allowed) |
| `mlx_cross_entropy(logits,targets)` | `targets` against the number of classes, `size(logits, 1)` |

These checks cover index arrays. The caller is still responsible for offsets
and strides passed to `mlx_as_strided`.

### Clamping indices inside a graph

Use `call mlx_clamp_indices(indices, extent, clamped, in_range[, size])` when
indices are computed in the graph. The call builds two outputs without
evaluating. `clamped` keeps the integer dtype and shape of `indices`, with
values limited to 1 through `extent - size + 1`. The default `size` is 1.
`in_range` is a rank-0 boolean array. It is true when no element needed
clamping, including on an empty index array.

Pass the same extents and sizes as in the previous table. For example,
clamp `idx` against `s(dim)` before `mlx_take(a, k, dim)`, where `k` is the
clamped result. Return the verdict from a compiled function or read it after
evaluation. Use `merge` with a comparison if out-of-range positions need a
fill value. The bounds use the indices' dtype. If the upper bound exceeds
that dtype's range, the lower bound is sufficient.

An invalid extent or slab size, non-integer array, or empty or stale handle
stops. Both results are `intent(out)`, so use a separate variable for
`clamped`. The `unit_ops` index suites cover both checks, including integer
limits, lazy graph construction, and a compiled gather. `unit_transforms`
checks the derivative through a take of clamped indices.

### Gather, scatter, and dynamic slices

- `mlx_take(a,indices,dim)` gathers whole slices: the indices' Fortran shape takes the place of dimension
  `dim`, `r(.., i1, .., ik, ..) = a(.., indices(i1, .., ik), ..)`. Its indices are one-based, shifted in
  the graph and unchecked, as `mlx_take_along_dim`'s (0 wraps to the last slice). Gathering a slab per index
  is cheaper than `mlx_take_along_dim`, which computes one index per output element. `mlx_take(a,indices)`
  without `dim` takes one-based positions in array element order and has the indices' shape.
- **Gather and scatter.** `mlx_gather(a,indices,dim,slice_sizes)` and `mlx_gather(a,indices,dims,slice_sizes)`
  (an array of index arrays, one per listed dimension) take slabs of `a`: `slice_sizes` gives the slab's
  extent along every dimension of `a`, the indices its one-based start along the listed ones. The result
  has the slab's shape followed by the index arrays' shape (MLX's layout, index dimensions first, read in
  Fortran order). `mlx_scatter(a,indices,updates,dim)` / `(a,indices,updates,dims)` write slabs back:
  `updates` has `a`'s shape with extent 1 along the listed dimensions, followed by the index arrays' shape;
  where positions repeat, which update stays is undefined. `mlx_scatter_add`, `mlx_scatter_max`,
  `mlx_scatter_min` and `mlx_scatter_prod` combine instead (repeats accumulate).
  `mlx_put_along_dim(a,indices,values,dim)` writes element by element, the inverse of `mlx_take_along_dim`.
  `mlx_scatter_add(a,indices,updates,dim)` with one index array chooses by rank: updates of rank
  `rank(indices) + rank(a)` are slabs; otherwise it adds element by element as `mlx_put_along_dim` writes
  (MLX's `scatter_add_axis`). No index is checked against the extents. Index arrays are of any integer
  dtype.
- `mlx_masked_scatter(a,mask,src)` replaces the elements where the boolean `mask` holds by the elements of
  `src`, taken in array element order; a mask of lower rank has the shape of `a`'s last dimensions.
- `mlx_slice(a,start,dims,slice_sizes)` is the dynamic slice: `start` is a rank-1 integer array of the graph
  holding one one-based position per listed dimension, `slice_sizes` the extents along every dimension; a
  dynamic section that leaves the array is not checked and reads or writes outside it.
  `mlx_slice_update(a,update,lower,upper[,stride])` returns `a` with the section replaced by `update`
  (bounds as `mlx_slice`'s; `update` broadcasts to the section with leading dimensions aligned);
  `mlx_slice_update_add`, `_max`, `_min`, `_prod` combine with the section instead;
  `mlx_slice_update(a,update,start,dims)` is the dynamic form.
- **One dimension of a section.** `mlx_slice(a, dim, lower, upper[, stride])` and
  `mlx_slice_update(a, update, dim, lower, upper)`, all scalars, take the section `lower:upper[:stride]` of dimension
  `dim` and every other dimension whole: `mlx_slice(w, 2, 3, 3)` is `mlx_slice(w, [1, 3, 1], [n1, 3, n3])` for a
  rank-3 `w`. Each builds the full form's bounds and calls it, so the result is the full form's bit for bit, with
  its bounds check (a bound outside 1 through the extent stops with "slice bounds outside array"); a `dim` outside
  the rank stops as every dimension argument does. The update form has no stride (five arguments), and the
  combining updates have no such form. There is no "from the end" and no section type: `size(a, dim)` is at hand,
  and a negative position would contradict positions from 1.

### Lookup and reinterpretation

- `mlx_searchsorted(sorted,values[,side])` returns, with the values' shape, the one-based int32 positions
  from 1 to n + 1 at which each value would be inserted into the ascending rank-1 `sorted`; `side` is
  `'left'` (the default, before equal elements) or `'right'`.
- `call mlx_unique(a,size,results[,fill])` returns four arrays: the distinct values in ascending order in
  `size` slots (a graph's shapes are fixed, so the caller gives the number of slots; unused ones hold
  `fill`, the smallest value by default; a smaller `size` truncates), the one-based position in array
  element order of each value's first occurrence, the one-based slot of every element (with `a`'s shape),
  and the count of each value (zero in an unused slot).
- `mlx_bitcast(a,dtype)` reads `a`'s bytes as another dtype and converts no value (MLX's `view`; the name
  `mlx_view` is the Fortran pointer view of section 4). Where the item sizes differ, the first Fortran
  dimension scales by their ratio: a float32 `(2n, ...)` array whose pairs along dimension 1 are (real,
  imaginary) reads as complex64 `(n, ...)`, and back. A contiguous input is reinterpreted in place; MLX
  copies a strided one first.

### Reductions and scans

`sum`, `product`, `maxval`, `minval`, `all`, `any`, `count`, `mlx_mean`,
`mlx_median`, and `mlx_logsumexp` accept one dimension, a list, or neither.
With no dimension argument they reduce all dimensions to a scalar.
Use `keepdims=.true.` to keep reduced dimensions at extent 1.
`mlx_var` and `mlx_std` divide by the count minus `ddof`, which defaults to zero.
`all`, `any`, and `count` treat nonzero values as true. `count` returns int32.
`all` and `any` return boolean arrays.

`mlx_mean`, `mlx_var`, and `mlx_std` convert integer and boolean input to
float32 before computing the statistic. This prevents the integer sum from
wrapping, as it can in MLX 0.32.4. Values beyond float32's exact range may
round. Integer `sum` and `product` retain the input's integer dtype and
its overflow behavior.

For a floating-point or complex input, `mlx_mean` scales by the largest
magnitude in the reduction, computes the scaled mean, then restores the scale.
For complex input the scale uses the real and imaginary parts. The gradient
through the scale is stopped. With a zero or non-finite scale, the plain
mean applies. An empty extent gives NaN. `mlx_logsumexp` uses MLX's stable
reduction. The initial dimension-form test uses `1e-5 * max(1, abs(reference))`
in log units, including for CPU float64 input.

For a reduced extent of zero, `maxval` and `minval` return the following
identities in the operand's dtype and reduction shape.

| Dtype | `maxval` | `minval` |
| --- | --- | --- |
| Real | Largest finite negative value | Largest finite positive value |
| Signed integer | `-huge-1` | `huge` |
| Unsigned integer | 0 | Largest representable value |
| Boolean | false | true |

Complex values have no order and are refused. Reducing only nonempty extents
of an empty array preserves the empty result. The `unit_ops` tests cover
the integer statistics, scaled means, and empty identities.

- `minloc(a,dim[,keepdims])` and `maxloc(a,dim[,keepdims])` return one-based int32 positions, choosing the
  first equal extremum; for a zero-size array they return zeros, as Fortran's do, where MLX's argmin and
  argmax refuse the array. `minloc(a)` and `maxloc(a)` return the subscripts of the first extremum in array
  element order as a rank-1 int32 array of size rank, as Fortran's do.
- **Scans**: `mlx_cumsum`, `mlx_cumprod`, `mlx_cummax`, `mlx_cummin`, `mlx_logcumsumexp` are
  `f(a[,dim][,reverse][,inclusive])`. They preserve the shape along `dim`; without `dim` they scan the
  elements in array element order and return rank 1. `reverse` scans from the last element; an exclusive scan
  leaves each element out of its own result (the first is the scan's identity: 0 for a sum, 1 for a product).
  MLX's optional result dtype is not offered.
- `mlx_softmax(a[,dim][,precise])` and `mlx_softmax(a,dims[,precise])`: along dimension 1 when no dimension is
  given, jointly over a list.

### Sorting and shape operations

- **Sorting**: `mlx_sort(a[,dim])`, `mlx_argsort(a[,dim])`, `mlx_partition(a,kth[,dim])`,
  `mlx_argpartition(a,kth[,dim])`, `mlx_topk(a,k[,dim])`. `kth` is the one-based sorted position put in
  place (below 1 stops, as a cut position of `mlx_split` below 1 does); positions returned are one-based int32. `mlx_topk` returns the k largest values (MLX returns no
  positions), in no defined order. MLX documents
  [stable argsort](https://ml-explore.github.io/mlx/build/html/python/_autosummary/mlx.core.argsort.html):
  equal elements retain their original order. This does not extend to
  [argpartition](https://ml-explore.github.io/mlx/build/html/python/_autosummary/mlx.core.argpartition.html),
  whose partitions have no defined order or lower-index membership guarantee at a tied boundary.
- **Shape**: `mlx_squeeze(a[,dim])`/`(a,dims)`, `mlx_expand_dims(a,dim)`/`(a,dims)` (positions in the
  result), `mlx_flatten(a[,start_dim,end_dim])` (merges the dimensions in array element order),
  `mlx_unflatten(a,dim,shape)`, `mlx_broadcast_to(a,shape)`, `mlx_tile(a,reps)` (one repetition count per
  dimension, the first dimensions when fewer are given), `mlx_repeat(a,repeats[,dim])`,
  `mlx_flip(a[,dim])`/`(a,dims)` (every dimension when none is given), `mlx_movedim(a,source,destination)`,
  `mlx_swapdims(a,dim1,dim2)`, `mlx_diff(a[,n,dim])` (first difference along dimension 1 by default),
  `mlx_atleast_1d`, `mlx_atleast_2d` ((n) becomes (n, 1)) and `mlx_atleast_3d` (MLX's rule read in Fortran
  order: (n) becomes (1, n, 1) and (m, n) becomes (1, m, n)). `cshift(a,shift[,dim])` is Fortran's: element i
  of the result is element i + shift, along dimension 1 by default (MLX's roll by -shift);
  `cshift(a,shifts,dims)` shifts each listed dimension. `mlx_pad(a,width[,value,mode])` pads every side of
  every dimension, `mlx_pad(a,low,high[,value,mode])` takes the widths before and after each Fortran
  dimension; `value` is an array (zero by default) and `mode` goes to MLX as given (`'constant'` by default; `'edge'`
  is tested).
  `mlx_as_strided(a,shape,strides[,offset])`: element (i1, ..., ir) of the result is element
  `1 + offset + sum((i_d - 1)*strides(d))` of `a` in array element order (a strided `a` is made contiguous
  first, since MLX strides over the buffer); nothing checks that it lies inside.
  `mlx_number_of_elements(a[,dims,inverted,dtype])` is the product of the extents as a rank-0 array.
- **Lists of arrays** come back through an allocatable `intent(out)` array of handles, so these are
  subroutines: `call mlx_split(a,num,parts[,dim])` (equal parts) and `call mlx_split(a,indices,parts[,dim])`
  (cut before each one-based position: `[4, 7]` gives 1:3, 4:6 and 7:), `call mlx_unstack(a,parts[,dim])`,
  `call mlx_broadcast_arrays(arrays,results)`, `call mlx_meshgrid(arrays,grids[,sparse])`. An omitted `dim`
  is the last dimension for `mlx_split`, `mlx_unstack` and `mlx_stack(arrays[,dim])` (MLX's first axis), where
  `dim` of `mlx_stack` is the new dimension's position in the result. `mlx_meshgrid` uses matrix indexing in
  the Fortran view: grid i has shape (n1, ..., nk) and varies along dimension i (extent 1 elsewhere when
  sparse); MLX's `indexing` argument is not offered (its `'xy'` is the same call with the first two arrays,
  and the first two grids returned, exchanged).
- **Matrices and constructors**: `mlx_diag(a[,k])`, `mlx_diagonal(a[,offset,dim1,dim2])` (the diagonal is
  dimension 1 of the result, the other dimensions follow in order), `mlx_trace(a[,offset,dim1,dim2,dtype])`,
  `mlx_tril(a[,k])`, `mlx_triu(a[,k])` (on dimensions 1 and 2 of every batch), `mlx_identity(n[,dtype])`,
  `mlx_eye(n[,m,k,dtype])` and `mlx_tri(n[,m,k,dtype])` (shape (n, m)), all in the Fortran view of section 2.
  `mlx_linspace(start,stop[,num,endpoint,dtype])` takes real64 bounds, 50 points and float32 by default and
  includes `stop` unless `endpoint=.false.`. `mlx_bartlett(m)`, `mlx_blackman(m)`, `mlx_hamming(m)` and
  `mlx_hanning(m)` are float32 windows of m points.

### Elementwise functions and predicates

- **Elementwise functions** keep the intrinsic's name where the value semantics agree, with an array result
  whose kind follows MLX's rules: `abs`, `sin`, `cos`, `tan`, `sinh`, `cosh`, `tanh`, `log`, `log10`, `erf`,
  `asin`, `acos`, `atan`, `asinh`, `acosh`, `atanh`, `atan2(y,x)`, `modulo(a,p)`, `min(a,b)`, `iand`, `ior`,
  `ieor`, `not`, `shiftl`, and the operators `**`, `.eqv.`, `.neqv.` and unary `+`. `floor`, `ceiling` and
  `aint` (truncation) keep the input's float kind, unlike Fortran's integer `floor` and `ceiling`.
  `modulo` takes the divisor's sign, as Fortran's; `mlx_floor_divide(a,b)` is `floor(a/b)` and
  `call mlx_divmod(a,b,quotient,remainder)` returns both from one node. `mlx_round(a[,decimals])` rounds
  halves to even (0.5 to 0, 2.5 to 2), unlike `anint` and `nint`; `mlx_sign(a)` is the signum of one argument,
  unlike Fortran's `sign(a,b)`. `mlx_right_shift` is arithmetic on signed integers (Fortran's `shifta`, not
  the logical `shiftr`). The other names are MLX's: `mlx_sigmoid`, `mlx_square`, `mlx_reciprocal`,
  `mlx_rsqrt`, `mlx_expm1`, `mlx_log1p`, `mlx_log2`, `mlx_erfinv`, `mlx_degrees`, `mlx_radians`,
  `mlx_logaddexp`, `mlx_clip(a,a_min,a_max)`, `mlx_nan_to_num(a[,nan,posinf,neginf])` (NaN to 0 and the
  infinities to the kind's largest finite values by default), `mlx_stop_gradient` and `mlx_copy` (a new
  graph node; assignment shares the node instead).
- **Predicates and tests** return boolean arrays: `mlx_isnan`, `mlx_isinf`, `mlx_isfinite`, `mlx_isposinf`,
  `mlx_isneginf`; `mlx_isclose(a,b[,rtol,atol,equal_nan])` is `|a-b| <= atol + rtol*|b|` with NumPy's
  defaults rtol = 1e-5, atol = 1e-8 and NaNs unequal; `mlx_allclose` (same arguments) and
  `mlx_array_equal(a,b[,equal_nan])` (same shape and values, any dtypes) return rank-0 boolean arrays.

### Defaults and array creation

- **Dimension 1 by default.** A function whose MLX default is the last axis (a softmax, `mlx_diff`, the norms
  and `rope` of `fast`, attention) acts on Fortran dimension 1, the contiguous one, when no dimension is given.
- `mlx_zeros(shape[,dtype])` and `mlx_ones(shape[,dtype])` default to float32.
  `mlx_full(shape,vals[,dtype])` takes an array (broadcast with leading dimensions aligned, of its kind by
  default) or a scalar (float32 for a real value, int32 for an integer one, by default).
  `mlx_zeros_like(a[,dtype])`, `mlx_ones_like(a[,dtype])` and `mlx_full_like(a,vals[,dtype])` take `a`'s shape
  and, by default, its kind. A float64 fill keeps a real32 value's rounding. `mlx_arange(start,stop[,step,dtype])` takes real64
  scalar bounds, defaults to unit step and float32, and excludes `stop`; negative steps are supported.

### Matrix products

- `matmul(a,b)` multiplies Fortran dimensions 1 and 2 and broadcasts dimensions 3 and above. Complex
  multiplication does not conjugate either operand; use `conjg` explicitly when needed. **MLX multiplies
  floating-point and complex matrices only:** operands whose promoted kind is an integer kind (two integer
  arrays) stop, unlike Fortran's integer `matmul`; convert with `mlx_astype` first. An integer operand with a
  real one is promoted and multiplied.
- **Products of chosen, masked and segmented matrices.** Three products of real matrices in the Fortran view,
  with no transpose and no copy: the operands are exchanged, as for `matmul` (MLX's product of the transposes
  is the transpose of the Fortran product), and the lists and masks are exchanged with them; the only added
  node is the shift of a list or of the segments to MLX's 0-based values. With a list, a mask or segments,
  complex and integer operands stop (without, the first two are `matmul`, which takes complex operands and
  refuses two integer ones).
  - `mlx_gather_mm(a,b[,lhs_indices,rhs_indices,sorted_indices])`:
    `r(:,:,i) = matmul(a(:,:,lhs_indices(i)), b(:,:,rhs_indices(i)))`. An index is the one-based number of a
    matrix in array element order over dimensions 3 and up of its operand: matrix 4 of a (m, k, 3, 2) array is
    `a(:,:,1,2)`. The two index arrays broadcast together with leading dimensions aligned, and their shape
    follows dimensions 1 and 2 of the result. An absent list takes the operand's matrices in order, with the
    shape of its batch dimensions; with neither list the result is `matmul`'s, bit for bit.
    `sorted_indices=.true.` tells MLX that the one list given is ascending. Index arrays are of any integer
    dtype, shifted in the graph and unchecked, as every index. With lists the bits are not promised against
    `matmul` of the same matrices: measured on MLX 0.32.4, the GPU's generic route
    differed from a loop of `matmul` in most elements at one small shape (16 by 128 by 244) and in none at three
    larger ones, the sorted route (one column, the list ascending) equalled it and the unsorted matrix-vector
    route did not; the CPU device equalled it everywhere.
  - `mlx_block_masked_mm(a,b[,block_size,mask_out,operand_masks])`: `matmul(a,b)`, batched, with blocks of
    `block_size` rows and columns left out (32 or 64, MLX's two sizes; 64 by default). A mask has one element
    per block, `ceiling(extent/block_size)` along each of its two matrix dimensions, then the batch
    dimensions: `mask_out(i,j)` for block (i, j) of the result, `operand_masks(1)` for the blocks of `a` (rows
    by inner dimension) and `operand_masks(2)` for those of `b` (inner dimension by columns), both applied
    before the product and given together (an all-true mask leaves an operand whole). A boolean mask keeps a
    block or zeroes it; a real mask multiplies it. A block a mask drops is exactly zero. Without masks the
    result is `matmul`'s, bit for bit.
  - `mlx_segmented_mm(a,b,segments)`: two matrices (rank 2) cut along the inner dimension.
    `segments(1,i)` and `segments(2,i)` are the first and the last inner index of segment i, inclusive and
    one-based, and `r(:,:,i) = matmul(a(:,s1:s2), b(s1:s2,:))`; a last index below the first gives zeros, as
    an empty section does (measured on both devices for gaps up to 299). The segments' dimensions 2 and up
    follow dimensions 1 and 2 of the result. The wrapper checks what MLX does not: the two ranks, equal
    inner extents, and a first dimension of extent 2 for `segments` (the shift of the bounds would otherwise
    broadcast a (1, n) array into pairs). The bounds themselves are values of the graph and are not checked
    against the inner extent, as no index is.
  - MLX v0.32.4 evaluates the gathered and the masked product in float32 only: built on float64 operands they
    fail the evaluation on the CPU with a status ("Currently only supports float32"). The segmented product is
    float64 on the CPU. The tests (`linalg_mm` of `unit_linalg`) judge an element by its error relative to
    `max(1, (|a| |b|)(i,j))` against real64 `matmul` of the same sections, at 4 epsilons of the result kind.
- **Other products.** The exchange of operands that serves `matmul` also puts the dimensions of an inner
  product, an outer product and a contraction in Fortran's order, `a`'s before `b`'s; none adds a node.
  - `mlx_addmm(c,a,b[,alpha,beta])`: `alpha*matmul(a,b) + beta*c` in one node, `c` broadcast, both factors
    real32 and 1 by default; a rank-1 `a` is a row and a rank-1 `b` a column, as for Fortran's `matmul`.
  - `mlx_inner(a,b)` sums over dimension 1 of both, without conjugation: `r(i...,j...)` is the sum over k of
    `a(k,i...)*b(k,j...)`. `mlx_outer(a,b)` is `r(i,j) = a(i)*b(j)` over the elements of each in array element
    order. `mlx_kron(a,b)` is the Kronecker product, `r((i-1)*p+k,(j-1)*q+l) = a(i,j)*b(k,l)` for a (p, q)
    `b`; a lower rank counts with trailing extents of 1.
  - `mlx_vecdot(a,b[,dim])` is the dot product along `dim` (1 by default) of two arrays of one rank, the first
    conjugated: Fortran's `dot_product`, batched. `mlx_cross(a,b[,dim])` is the cross product of the vectors of
    3 elements along `dim` (1 by default); vectors of 2 count with a third component of zero and give 3. The
    other dimensions broadcast, also between different ranks (the dimension reaches MLX as its axis `-dim`).
  - `mlx_tensordot(a,b[,n])` contracts the last `n` dimensions of `a` with the first `n` of `b` in order (2 by
    default; 1 is `matmul` for matrices); `mlx_tensordot(a,b,dims_a,dims_b)` contracts `dims_a(i)` with
    `dims_b(i)`. The result has the remaining dimensions of `a`, then those of `b`.
  - `mlx_einsum(subscripts,operands)`: each operand has one letter per dimension **in Fortran's order**, a
    repeated letter is summed over, and `...` stands for the dimensions not named, which broadcast aligned from
    the first. After `->` come the result's letters; without it the result has the letters that occur once,
    capitals first and each case in alphabetical order, then the ellipsis. So `'ij,jk->ik'` is `matmul`,
    `'ij->ji'` the transpose and `'ij...,jk...'` the batched product with the batch last. The wrapper reverses
    every term for MLX and always names the result (MLX's own default would read in reverse order).
  - `mlx_hadamard_transform(a[,scale])` is the Walsh-Hadamard transform along dimension 1, whose extent n is a
    power of two, times `scale` (real32; `1/sqrt(n)` by default, its own inverse).
  - `mlx_hadamard_transform` rejects float64 input before calling MLX; convert explicitly to float32 if
    that precision is suitable. MLX 0.32.4 and 0.32.5 otherwise defer the unsupported-type error until
    evaluation. The other products support float64 on the CPU. The
    tests (`linalg_products`) judge an element by its error relative to `max(1,` the same product of the
    magnitudes`)` against real64 loops, at 4 epsilons of the result kind.

### Factorizations and solvers

- **Matrices: factorisations, inverses, determinants, eigenvalues and solvers.** A Fortran matrix is
  dimensions 1 and 2, further dimensions a batch, and MLX sees its transpose. What that costs, per function:
  - nothing: `mlx_inv(a)`, `mlx_pinv(a)` ((n, m) for an (m, n) matrix), `mlx_det(a)`,
    `call mlx_slogdet(a,sign,logabsdet)`, and `call mlx_svd(a,u,s,vt)` or `call mlx_svd(a,s)` (`a = u diag(s)
    vt` with `u` (m, m), `s` descending, `vt` (n, n): MLX's factors of the transpose are these, exchanged; a
    complex `vt` is the conjugate transpose of v);
  - the other triangle asked of MLX: `mlx_cholesky(a[,upper])` (the lower `l` with `a = l l^T`, or the upper
    `u` with `a = u^T u`; the other triangle of the result is exactly zero), `mlx_cholesky_inv(factor[,upper])`
    (the inverse of `a` from that factor), `mlx_tri_inv(a[,upper])` (the other triangle of `a` is not read),
    `mlx_eigvalsh(a[,uplo])` (ascending; `'L'` by default);
  - a transpose of the result, a view: `call mlx_eigh(a,w,v[,uplo])`, the eigenvectors as the columns of `v`
    (conjugated as well for a Hermitian matrix);
  - a transpose of the operand and of every matrix that comes back, all views:
    `call mlx_qr(a,q,r)` (`q` (m, k), `r` (k, n), k the smaller extent), `call mlx_lu(a,p,l,u)` (row i of `a`
    is row `p(i)` of `matmul(l,u)`; `l` unit lower, `u` upper), `call mlx_lu_factor(a,lu,pivots)` (LAPACK's
    packed factors; row i was exchanged with row `pivots(i)`, for i = 1, 2, ... in turn),
    `call mlx_eig(a,w,v)` and `mlx_eigvals(a)` (complex64 results, right eigenvectors as the columns of `v`,
    the same order of eigenvalues in both), `mlx_solve(a,b)` and `mlx_solve_triangular(a,b[,upper])`
    (`matmul(a,x) = b`; `b` is a vector, or right-hand sides as the columns of matrices, and `x` has its shape;
    `mlx_solve` needs the same batch dimensions on `a` and `b`, `mlx_solve_triangular` broadcasts them).
  - `p` and `pivots` are one-based int32 (binding rule for index results). Results that MLX returns as several
    arrays are subroutine arguments.
  - **Device.** MLX v0.32.4 implements all of these on the CPU only (the probe
    `scripts/probes/mlx_behaviour_probe.c` lists each refusal of the GPU stream). The wrappers submit them to
    the CPU's default stream whatever the default device; the transposes and the index shift stay on the
    default device, and MLX evaluates a graph that crosses the two (unified memory, no copy; on a CUDA card a
    transfer MLX manages). float64 remains a
    CPU-device dtype: a float64 operand needs the CPU as the default device.
  - **Dtypes.** Real float32 and float64; `mlx_svd`, `mlx_eigh`, `mlx_eigvalsh`, `mlx_eig` and `mlx_eigvals`
    also take complex64. `mlx_eig` and `mlx_eigvals` return complex64 whatever the operand.
  - The tests (`linalg_matrix`) compare no factor: a backward error (`|a - factors|_F/|a|_F`), a residual
    (`|a x - 1|_F/(|a|_F |x|_F)`, `|a x - b|_F/(|a|_F |x|_F + |b|_F)`), the departure of a factor from
    orthogonal and the error of eigenvalues and singular values against a constructed spectrum are held to
    10 n epsilons of the result kind (n the larger extent); shapes, triangles, the permutation and the order
    are exact; a determinant is judged against real64 Gaussian elimination at 4 epsilons.

### Norms

`norm2(a[, dim][, keepdims])` and `norm2(a, dims[, keepdims])` compute the
Euclidean norm of the magnitudes. With no dimensions they reduce the
whole array. With two dimensions they give the Frobenius norm over
the matrices spanned by those dimensions.

For floating-point and complex arrays, `norm2` divides by the largest
magnitude in the reduction before squaring, then restores the scale
after taking the square root. For complex inputs the scale is the largest
magnitude of the real or imaginary components. The gradient through the
scale is stopped. This avoids overflow or underflow from squaring values
such as 1e20 or 1e-30 in float32 when the norm itself is representable.
For zero or non-finite scales, MLX's result applies. Zero and empty
reductions give zero, an infinity gives positive infinity, and a NaN
gives NaN. The derivative is `a/norm2(a)` away from zero and non-finite
at zero. Integer input uses MLX's computation.

`mlx_norm` takes a real64 order, with the same dimension and `keepdims`
forms. With no dimensions, rank 1 means a vector and rank 2 a matrix
over dimensions 1 and 2. A higher rank requires explicit dimensions.
For matrix norms, the first listed dimension runs along rows and the
second along columns.

| Form | Order | Result |
| --- | --- | --- |
| Vector | General order `p` | The sum of `abs(a)**p`, raised to `1/p`. |
| Vector | 0, +infinity, -infinity | Nonzero count, largest magnitude, or smallest magnitude. |
| Matrix | 1, -1, +infinity, -infinity | Largest or smallest column sum, or largest or smallest row sum, respectively, of magnitudes. |
| Matrix | 2, -2 | Largest or smallest singular value. |
| `mlx_norm_matrix` | `'fro'`, `'nuc'` | Frobenius norm or sum of singular values. Defaults to dimensions 1 and 2. |

`mlx_norm` uses MLX's arithmetic. Norms based on singular values run
on the CPU default stream. The other norms run on the default device.
The range and derivative checks are in `unit_linalg` and `unit_transforms`.

### Convolutions

- **Convolutions.** MLX's channels-last layouts read in Fortran order: the input is (C, W[, H[, D]], N), the
  kernels (C/groups, kW[, kH[, kD]], C_out), the result (C_out, W'[, H'[, D']], N).
  `mlx_conv1d`, `mlx_conv2d`, `mlx_conv3d`, `mlx_conv_general`, `mlx_conv_transpose1d`, `mlx_conv_transpose2d`
  and `mlx_conv_transpose3d` take `(input, weight[, spec])`, `spec` a `type(mlx_conv_spec)`: `stride`,
  `padding`, `dilation`, `output_padding`, `padding_hi`, `input_dilation` (integer lists, one value per spatial
  dimension **in Fortran's order, W first**; absent is the default, one value serves every dimension),
  `groups` (1) and `flip` (false). The wrapper reverses the lists for MLX.
  - A convolution is MLX's, a correlation: output element w' sums
    `input(:, (w'-1)*stride - padding + (k-1)*dilation + 1, n) * weight(:, k, o)` over k and the channels of the
    output channel's group, zeros outside the input. `mlx_conv_general` (one to three spatial dimensions, by
    the input's rank) also pads the far end by `padding_hi`, spreads the input by `input_dilation` and reverses
    the kernels with `flip` (a true convolution).
  - A transposed convolution adds `input(:, w, n) * weight(:, k, o)` to output element
    `(w-1)*stride - padding + (k-1)*dilation + 1`; the output's extent is
    `(W-1)*stride - 2*padding + dilation*(kW-1) + 1 + output_padding`. This holds for a padding up to
    `dilation*(kW-1)`: beyond it MLX v0.32.4 returns a shorter result. This upstream defect is fixed in
    0.32.5 ([PR 4688](https://github.com/ml-explore/mlx/pull/4688)), verified on M2 CPU and Metal.
  - A field a function does not take stops (`padding_hi`, `input_dilation` and `flip` outside
    `mlx_conv_general`, `output_padding` outside the transposed ones), as does a list of another length and
    `groups` below 1. MLX takes groups in one and two spatial dimensions only.
  - Every convolution wrapper rejects a float64 input or kernel operand before calling MLX, including
    mixed-dtype operands. Convert explicitly to float32 if that precision is suitable. MLX 0.32.4 and 0.32.5
    otherwise either silently compute in float32 or reject the dtype during evaluation, depending on the
    options. The tests (`conv`) judge float32 results against direct real64 sums, relative to `max(1,` the sum
    of magnitudes`)`, at 4 float32 epsilons on both devices.

### Fourier transforms

- `mlx_fft`, `mlx_ifft`, `mlx_rfft`, `mlx_irfft` take `(a,dim[,n,norm])`; `mlx_fft2` and `mlx_ifft2`
  take `(a,dims[,n,norm])` with two dimensions and, when supplied, two lengths paired with those
  dimensions. Explicit lengths truncate or zero-pad; omitted lengths use the input extents except
  `irfft`, whose default is `2*(extent-1)` (pass `n` for an odd-length real output).
- `MLX_FFT_NORMS%backward` is the default: the forward transform has negative exponent and no scale,
  the inverse has positive exponent and scale `1/n` (the product of lengths in two dimensions).
  `%forward` scales the forward transform instead; `%ortho` scales both by `1/sqrt(n)`.
  Every FFT wrapper rejects a `norm` outside these three `MLX_FFT_NORMS` values before calling mlx-c.
  `rfft` stores `floor(n/2)+1` complex values. MLX transforms use float32/complex64 even for CPU float64
  input, so the FFT tests use the documented float32 norm bound against independent double DFTs.
  A batch-wide norm bound does not establish accuracy for each signal separately. In Metal MLX 0.32.5,
  batched IRFFT can contaminate weak or zero signals with rounding from stronger batch members
  (reported to the MLX team with a reproducer). This remains an upstream limitation;
  dtype conversion alone does not remedy it.
- **Transforms over several dimensions.** `mlx_fftn(a[,dims,n,norm])` and `mlx_ifftn(a[,dims,n,norm])`
  transform the listed dimensions, every dimension when `dims` is absent, and treat the others as batches.
  `n` gives one length per transformed dimension, paired with `dims` in its order (with dimensions 1 to rank
  when `dims` is absent); a length pads with zeros or truncates, as in one dimension. Over two dimensions
  `mlx_fftn` gives `mlx_fft2`'s result bit for bit.
- **Real transforms over several dimensions: the half-size dimension is the first listed.**
  `mlx_rfftn(a[,dims,n,norm])` and `mlx_rfft2(a,dims[,n,norm])` keep the `n(1)/2+1` non-negative frequencies
  along `dims(1)` (dimension 1 when `dims` is absent) and every frequency along the other transformed
  dimensions: a real (n1, n2, n3) array has the complex (n1/2+1, n2, n3) spectrum, as a real-to-complex
  transform has in Fortran (FFTW's Fortran interface halves the first dimension, C's and NumPy's the last
  axis). Dimension 1 is MLX's last axis, so `mlx_rfftn(a)` is MLX's own default; for other choices the
  wrapper passes `dims(1)` last, where MLX halves. `mlx_irfftn(a[,dims,n,norm])` and
  `mlx_irfft2(a,dims[,n,norm])` are the inverses: `n` gives the real lengths, by default the extents and
  `2*(extent-1)` along `dims(1)`, so an odd length there needs `n`, as for `mlx_irfft`. An inverse real
  transform takes the half spectrum of a real array: the imaginary parts of the zero and the Nyquist
  frequency along the half-size dimension do not enter, and a length that cuts or pads one of the *other*
  dimensions makes an input that is no real array's spectrum (not tested, and not defined by MLX).
- `mlx_fftshift(a[,dims])` moves the zero frequency to the centre of each listed dimension (every dimension
  by default), element `extent/2 + 1`: Fortran's `cshift(a, -(extent/2), dim)`. `mlx_ifftshift(a[,dims])` is
  `cshift(a, extent/2, dim)` and undoes it; the two differ along a dimension of odd extent.
- `mlx_fftfreq(n[,d])` is the rank-1 float32 array of the n frequencies of a transform, in the transform's
  order, (0, 1, ..., -2, -1)/(n d) with the negative frequencies last and `d` the sample spacing (real64,
  1 by default); `mlx_rfftfreq(n[,d])` is the n/2+1 non-negative ones of a real transform.
  `mlx_fftshift(mlx_fftfreq(n))` ascends, with zero at element n/2+1.
- The tests of these transforms (`fft_nd` of `unit_fft`) judge a result by its largest error relative to
  `max(1, the largest |reference| of the result)` against a direct real64 DFT: an element near a zero of a
  spectrum carries the rounding of the whole transform. The frozen tolerances are 4 float32 epsilons, and
  4.18 and 4.02 for `mlx_irfftn` and `mlx_irfft2`.

## 11. Fortran callbacks and graph compilation

`f = mlx_function(callback)` (or `call f%new(callback)`) owns an mlx-c closure. Its callback is a
checked Fortran subroutine:

```fortran
subroutine callback(inputs, outputs, status)
    type(mlx_array), intent(in) :: inputs(:)
    type(mlx_array), allocatable, intent(out) :: outputs(:)
    integer, intent(out) :: status
end subroutine callback
```

### Returning outputs and errors

On success, allocate `outputs`, assign its elements individually and set `status=0`. On failure,
return a nonzero status; outputs are discarded. A zero status with unallocated outputs or an empty/stale
output handle is converted to a failure. An allocated zero-length output list is distinct from an
unallocated list. Validate callback inputs before building a graph and use `status=` on checked calls;
callbacks must return errors rather than stop. The wrapper cannot intercept a user callback's `stop`
or a programming error in an unchecked graph-building operation.

### Applying a closure

`call f%apply(inputs,outputs[,status])` applies the closure. It replaces the caller's allocatable output
list, returns checked errors and publishes no outputs on failure. Without `status`, failure stops only
after the C call has returned. The callback and its captured host state must remain valid while any
function copy can call it; a module procedure is the normal choice. A callback may apply another
function with `status=` and propagate that status; the apply entry and C trampoline are recursive,
including during compiled tracing.

### Tracing a compiled closure

`g = mlx_compile(f[,shapeless])` builds a compiled closure. `shapeless` defaults to false; true permits
the same traced graph to serve different extents at the same rank/dtype. The callback must express
shape-independent graph operations for that use. Choose the device before tracing and use a separately
created function for each device. Compilation does not promise numerical equality across arbitrary
shape changes or fused floating-point expressions.

### Counting callbacks

`f%trace_count()` counts callback invocations shared by copies and compiled derivatives of `f`.
Uncompiled applies also increment it. Taking the count difference around compiled calls measures tracing;
the two-tile test observes one trace per device. This is object state, not a global counter.

### Ownership and compiler restrictions

Function assignment retains the registered closure; `kill` is idempotent and finalization releases it.
The compiled closure keeps the callback payload alive after the original function is killed. The
existing registry also tracks closures, so `mlx_live_count()` includes both arrays and functions.
Assignment between empty functions, empty `kill` and empty finalization touch no shared state and
are safe inside an OpenMP region; they do not initialize the runtime. A live handle on either side
of assignment, or on release, still invokes the one-thread guard.
The unsupported bitwise-copy and temporary-result forms of section 3 also apply to function handles.

The checked subroutine also avoids a GNU Fortran 16.2 bug. When a
finalizable allocatable array function result is used as an argument, the
compiler can free the result before calling its finalizer (a reproducer is kept in the maintainers' record).

See section 14 for derivatives. mlx-c 0.8.0 exposes `vmap` only through
its detail interface, so the public Fortran wrapper does not include it.

## 12. Custom kernels: Metal and CUDA sources

Create a kernel with `k = mlx_custom_kernel(spec)` or
`call k%new(spec[, status])`. The spec has type `mlx_custom_kernel_spec`.
`call k%apply(inputs, outputs[, status])` adds an application to the graph.

The constructor selects `cuda_source` on CUDA and `source` on Metal.
A CPU-only build selects the Metal source but refuses the application.
Keep a graph version of the calculation for the CPU and for checking
the kernel. Use the same spec and call interface on both GPU backends.

### Kernel specification

Fill the spec components by assignment.

| component | meaning | default |
| --- | --- | --- |
| `name` | the kernel's name (MLX builds the function's name from it) | required |
| `source` | the body of the Metal function; MLX writes its signature | required on a Metal or CPU-only MLX |
| `cuda_source` | the body of the CUDA function; MLX writes its signature | required on a CUDA build |
| `header` | declarations placed before the function (helper functions), by both backends: a CUDA build compiles them with NVRTC, where a plain function is device code; a header only Metal compiles needs a CUDA header of its own, added when a kernel needs one | none |
| `input_names(:)`, `output_names(:)` | the names the buffers take in the source, in the order of `inputs` and `outputs` | no input; at least one output |
| `grid(3)`, `threadgroup(3)` | the threads launched and their grouping, as (x, y, z); they are not array shapes and are not reversed. Metal launches exactly the grid; CUDA launches `ceil(grid/threadgroup)` whole blocks of `min(threadgroup, grid)` threads, so a CUDA source guards its index | `[1, 1, 1]` each |
| `shared_memory` | the dynamic shared memory of a CUDA launch, in bytes (MLX raises the function's limit above 48,000 B); Metal sizes `threadgroup` memory in the source | 0 |
| `output_shapes(:)` | the outputs' Fortran shapes, one after another | required |
| `output_ranks(:)` | how many extents of `output_shapes` each output takes (0 for a rank-0 output) | the outputs share the extents equally |
| `output_dtypes(:)` | one `MLX_DTYPES` member per output | float32 |
| `template_dtype_names(:)` with `template_dtypes(:)`, `template_int_names(:)` with `template_ints(:)`, `template_bool_names(:)` with `template_bools(:)` | template parameters of the Metal function: a type name, an `int` or a `bool` per name | none |
| `init_value` | when set, every output is filled with it before the kernel runs | not set: the outputs start undefined |
| `ensure_row_contiguous` | MLX copies a strided input (a transpose, a section) first, so the source sees the array's elements in array element order | `.true.` |
| `atomic_outputs` | Metal's: the outputs are `atomic<T>` buffers, for threads that add to the same element (a CUDA source calls `atomicAdd` on a plain output) | `.false.` |
| `verbose` | MLX prints the source it generates at each application | `.false.` |

`new` validates the spec once and stops on an invalid one (no name, no output, shapes that do not match the
outputs, a dtype outside `MLX_DTYPES`, a grid or threadgroup below 1, a negative `shared_memory`, a template name
without its value). A spec without the source of the backend MLX was built with is refused: with `status` a
status and a message, the kernel left empty, so that the caller runs its graph form; without it a stop. The launch configuration belongs to the kernel object: another grid or output shape is another
kernel, built from the edited spec. That is cheap, because MLX compiles a generated source once per process:
on the M5 Ultra the first evaluation of a new source took 60 ms, and building, applying and evaluating a
second kernel object with the same source and another grid took 0.2 ms.

### Metal arguments

For an input named `a` the source gets `const device T* a` with T the input's dtype
(`float`, `int`, `complex64_t` with members `real` and `imag`, ...); also `a_shape`, `a_strides` and `a_ndim`
when the source names them. An input of fewer than 8 elements is passed in Metal's `constant` address space,
and a rank-0 input as a reference: `scale`, not `scale[0]`. An output named `out` is `device T* out`, or
`device atomic<T>* out` under `atomic_outputs`, rank 0 included (`out[0]`). The Metal attributes the source
names (`thread_position_in_grid`, `threads_per_grid`, `threads_per_simdgroup`, ...) become arguments, and
MLX's kernel utilities (`elem_to_loc`, ...) are in scope.

### CUDA arguments

MLX 0.32.5 generates a function named `custom_kernel_` followed by the kernel name and
a suffix derived from the template arguments. It declares the function
`__global__ void` in namespace `mlx::core::cu`, with
`cooperative_groups` as `cg` and MLX's device utilities in scope. An input named `a` is `const T* a`
(complex64 is `mlx::core::cu::complex64_t`, `cuda::std::complex<float>`, with methods `real()` and `imag()`), a
rank-0 input too (`scale[0]`); `a_shape` and `a_strides` are fixed arrays of ten (`Shape`, `Strides`; pass
`a_shape.data()` to `elem_to_loc`) and `a_ndim` an `int`, when the source names them. An output named `out` is
`T* out`. Template parameters become `constexpr int` and `constexpr bool` locals and `using` aliases. A thread's
index is `blockIdx.x * blockDim.x + threadIdx.x` (y and z alike); since whole blocks run, the source compares it
with the extent before it reads or writes. MLX compiles the source with NVRTC at the first evaluation, once per
source, for the GPU's architecture. `scripts/check_cuda_sources.sh` wraps and compiles the tree's CUDA sources
the same way on a machine without a GPU.

### Indexing the buffers

Use MLX's row-major, zero-based layout. A Fortran array `a(n1, n2)` is
MLX's `[n2, n1]`: in the source `a_shape[0]` is n2, `a_shape[1]` is n1, and element `a(i, j)` is
`a[(j-1)*n1 + (i-1)]`. In general element (i1, ..., ir) is at `(i1-1) + n1*((i2-1) + n2*(...))`, its
position in Fortran's array element order less one, and `a_shape[k]` is the extent of dimension r - k. One
thread per element, `elem = thread_position_in_grid.x` with `grid = [size, 1, 1]`, therefore visits the
array in array element order; the first subscript is `elem % a_shape[r-1] + 1`. With `grid = [n1, n2, 1]`,
`thread_position_in_grid.x` is i - 1 and `.y` is j - 1. Index values that a Fortran program passes in an
array are whatever it stored: the tests pass 1-based bins and the source subtracts 1. A worked example, the
kernel that adds to each element of a rank-2 array the number of its column:

```fortran
spec%name = 'add_column'
spec%input_names = ['inp']
spec%output_names = ['out']
spec%source = 'uint elem = thread_position_in_grid.x;'//new_line('a')// &
              'out[elem] = inp[elem] + float(elem / inp_shape[1] + 1);'
spec%cuda_source = 'int elem = blockIdx.x * blockDim.x + threadIdx.x;'//new_line('a')// &
                   'if (elem >= inp_shape[0] * inp_shape[1]) return;'//new_line('a')// &
                   'out[elem] = inp[elem] + float(elem / inp_shape[1] + 1);'
spec%grid = [size(x), 1, 1]
spec%threadgroup = [64, 1, 1]
spec%output_shapes = shape(x)
k = mlx_custom_kernel(spec)
call k%apply([a], outputs)          ! outputs(1) has x's shape and holds x(i, j) + j
```

With `ensure_row_contiguous = .false.` a strided input reaches the source as its buffer, in storage order:
the source then goes through `elem_to_loc(elem, a_shape, a_strides, a_ndim)` (on CUDA
`elem_to_loc(int64_t(elem), a_shape.data(), a_strides.data(), a_ndim)`).

### Errors at application or evaluation

`apply` is a checked procedure. It returns a status, with `outputs` unallocated and MLX usable,
when the default device is the CPU ("[metal_kernel] Only supports the GPU"; on a CPU-only MLX "[metal_kernel]
No Metal back-end"; on CUDA "[custom_kernel] Only supports the GPU"), when the number of inputs is
not the number of input names, when an input is empty or stale ("mlx_custom_kernel apply: an input array is
empty or stale"), and when an output is float64 (MLX has no float64 on the GPU). The source
is compiled at the first evaluation of a result, so a source that does not compile fails `mlx_eval`, `mlx_to`
or `mlx_view` with a status; `mlx_last_error()` then holds the compiler's message (Metal's, or NVRTC's) with the
source line. On Metal a threadgroup above the device's limit (1,024 threads on the M5 Ultra, checked before the
grid clips it) fails the evaluation too. CUDA clips the block to the grid without that check.

MLX 0.32.4 on CUDA cannot compile a negative integer template argument
because the generated kernel name contains a minus sign. Pass the value
as an input or use a shifted constant on that version. The pinned MLX 0.32.5 handles
negative integer template arguments directly, verified on Blackwell.

An empty or stale kernel stops in `apply`, as an empty array stops an operation.

### Kernel lifetime

A kernel is a counted handle like `mlx_function`: assignment shares it, `kill` is idempotent,
finalization releases it, and it counts as one object in `mlx_live_count()`. A graph keeps what it needs of
an applied kernel, so the kernel object may be killed before its outputs are evaluated. Empty kernels may be
copied and killed anywhere; a live one only from the submitting thread. The unsupported forms of section 3
apply.

### Kernels in compiled graphs

A callback may build and apply a kernel and use the result in further
operations; `mlx_compile` then traces the kernel as one node. `apply` takes `status=`, which the callback
returns; building a kernel from an invalid spec stops, as an operator does on a program error, so a callback
builds only from a spec known to be valid. The grid and the output shapes are those of the trace: a
compiled function that holds a kernel is for the shapes it was traced with; MLX refuses to compile one
shapeless ("CustomKernel cannot infer output shapes", returned through the status; MLX 0.32.4).

### The compiled-kernel cache on CUDA

On CUDA, MLX compiles a kernel's source with NVRTC at its first evaluation in every process:
1.2 to 1.8 s a kernel on an RTX PRO 5000 Blackwell. A program that starts many processes
names a directory in which MLX keeps the compiled kernels, and a later process loads them:

```fortran
call mlx_set_kernel_cache_dir('/opt/myprogram/mlx_kernels', status=st)
```

- **Call it first.** MLX reads the directory once, from its variable `MLX_PTX_CACHE_DIR`, and
  the call sets that variable. After any other call of the library it is refused with a status.
- **The environment wins.** If `MLX_PTX_CACHE_DIR` is set already, the call keeps it and returns
  status 0. `mlx_kernel_cache_dir()` returns the directory in effect, or an empty string.
- **The directory is private.** An entry is code that the GPU runs. The path is absolute, and
  missing components are made with mode 0700. The call refuses a symbolic link, a directory of
  another user, and one that its group or others can write. A directory named through the
  environment is the user's responsibility.
- **Every machine reaches it.** Name a directory that every machine starting the program mounts,
  such as one beside the program's installation: a cluster's nodes may not mount a home
  directory. Machines with different GPUs share a directory safely, because an entry's name
  holds the architecture.
- **A cache failure costs a compile.** A missing, truncated or altered entry, an entry written for
  another MLX version, GPU architecture or NVRTC version, and a directory that cannot be written
  leave an evaluation's result and status as they are without the cache.
- **Nothing is evicted.** An entry takes about 0.3 MB a kernel. Removing the directory is safe
  at any time.
- **Without a directory, custom kernels are not cached.**
- **Metal and CPU-only builds.** The call returns status 0 and does nothing. Metal compiles a
  kernel in milliseconds.

The entries are written by the MLX that `scripts/build_mlx_deps.sh` builds, which applies
`scripts/patches/mlx-v0.32.5-kernel-cache.patch`. Another CUDA build of MLX reads the directory
and writes no custom kernel to it. The CTest entry `kernel_cache` runs
`scripts/check_kernel_cache.py`, which holds these statements across processes.

### Math mode and validation

mlx-c uses MLX's default safe math mode. In Metal tests with MLX 0.32.4,
that mode preserves compensated sums. `metal::precise::exp` was within
one rounding unit of the correctly rounded result, compared with 62 for
plain `exp` in the same probe. Use the precise functions where the
calculation requires that accuracy.

`unit_fast` exercises kernel signatures, launch layouts, strided inputs,
atomics, compilation, and checked failures. Keep both backend sources and
guard the CUDA thread index. The named `kernel_sources` suite can write
records for `scripts/check_cuda_sources.sh` to compile with NVRTC for
`sm_100a` and `sm_120a`. It checks compilation. GPU execution was validated
on Blackwell cards.

A fixed reduction tree can give repeatable results. Colliding floating-point
atomic updates can change addition order between runs. Synchronize work
using threadgroup memory before any thread reads values produced by another.
The [kernel forms page](../algorithms/10_kernel_forms.md) records the
threadgroup, SIMD, and template-cost probes. Prefer input values for
sizes that vary between calls, since changing a template value can
trigger another compilation.

## 13. Random numbers

MLX uses the counter-based Threefry generator. A key is a uint32 array of two
elements. Each sampler takes an optional `key`. With a fixed MLX version,
device, key, and shape, the draw is deterministic. Some distributions differ
by a few rounding units across devices. A dependency upgrade can change the
sequence, so the tests check the golden keys and their split exactly.

Without an explicit key, a draw advances MLX's key for the submitting thread.
Use `call mlx_random_seed(seed)` to reset it.

- **Keys.** `mlx_random_key(seed)` is the key of a seed, a default or a 64-bit integer: a default integer is
  extended to 64 bits with its sign, and MLX reads the 64 bits as an unsigned integer, element 1 of the key being
  the high 32 bits and element 2 the low ones (the key of 42 is (0, 42), of -1 (2**32 - 1, 2**32 - 1)). The first
  draw after `mlx_random_seed(seed)` uses the second key of the split of that seed's key.
  `call mlx_random_split(key, first, second)` gives two new keys; `call mlx_random_split(key, num, keys)` gives
  `num` of them as one (2, num) array, key i being `keys(:, i)`, and `call mlx_unstack(keys, parts)` turns it
  into a list of keys. The results are `intent(out)`: `call mlx_random_split(key, key, sub)` passes one variable
  twice, which Fortran forbids, and stops on an emptied key; split into two other variables and assign. A key
  that is given must be a live array: an empty or stale one stops, and MLX stops on a key of another dtype or
  shape.
- **Shapes.** Every sampler of independent values takes the sample's Fortran shape first. A sample of Fortran
  shape (n1, ..., nr) is MLX's sample of shape [nr, ..., n1] for the same key, read in array element order; with
  MLX 0.32.4 a (4, 3) and a (12) sample of one key hold the same twelve values in that order. An empty shape,
  `[integer ::]`, gives a rank-0 sample. Array parameters broadcast to the shape with leading Fortran dimensions
  aligned, as operands do: a (2, 1) mean gives the two rows of a (2, n) sample their own means.
- **The samplers.**
  - `mlx_random_bits(shape[, width, key])`: unsigned integers of `width` bytes, 4 (uint32) by default, 2 (uint16)
    or 1 (uint8); another width stops.
  - `mlx_random_uniform(shape[, low, high, dtype, key])`: `low + (high - low) u` with `u` uniform in [0, 1); the
    bounds are arrays, 0 and 1 by default (`mlx_from(-1.)` makes a rank-0 one). The sample lies in [low, high)
    up to the rounding of that expression: with bounds far from zero (10 and 12) an element can round to `high`.
  - `mlx_random_normal(shape[, loc, scale, dtype, key])` with real32 `loc` and `scale` (0 and 1), and
    `mlx_random_normal(shape, loc[, scale, dtype, key])` with arrays: `loc` is the mean, `scale` the standard
    deviation. MLX 0.32.4 does not hold these two arrays to `shape` (it returns the broadcast of the three; later
    versions refuse), so the wrapper stops when the result has another shape (the guard `guard_normal_shape`).
  - `mlx_random_laplace(shape[, loc, scale, dtype, key])`: real32 `loc` and `scale`; the variance is 2 scale**2.
  - `mlx_random_gumbel(shape[, dtype, key])`: the standard Gumbel distribution.
  - `mlx_random_truncated_normal(shape, lower, upper[, dtype, key])`: the standard normal distribution kept
    inside [lower, upper], arrays.
  - `mlx_random_randint(shape, low, high[, dtype, key])`: integers from `low` to `high - 1`, arrays; int32 by
    default. These are values, not positions: `high` is excluded, as in MLX.
  - `mlx_random_bernoulli(shape, p[, key])`: booleans, true with probability `p`, a real array.
  - `mlx_random_multivariate_normal(mean, cov[, shape, dtype, key])`: vectors along dimension 1. `mean` is
    (n, ...) and `cov` (n, n, ...), a symmetric matrix in dimensions 1 and 2; `shape` is the shape of the batch of
    vectors (none by default), and the result is (n, shape) broadcast with the batch dimensions of `mean` and
    `cov`. float32 only. MLX takes the root of `cov` by a singular value decomposition, which it implements on
    the CPU only, so the draw runs on the CPU's default stream whatever the default device (section 7); without
    a key, MLX 0.32.4 splits its global key on the default device first, and evaluates the graph across the two.
  - `mlx_random_categorical(logits[, dim, num_samples, shape, key])`: categories drawn with the unnormalised
    log-probabilities that `logits` holds along `dim` (dimension 1 by default, MLX's last axis). The result is
    **one-based int32**: category c is element c of `logits` along `dim`. Without `num_samples` and `shape`, one
    draw per distribution, with `logits`' other dimensions; with `num_samples`, that many per distribution along
    a new first dimension, (num_samples, ...); with `shape`, a sample of that Fortran shape, to which `logits`'
    other dimensions broadcast with leading dimensions aligned ([4, 5] for four distributions drawn five times:
    the distributions lie along dimension 1). `num_samples` and `shape` together stop (the guard
    `guard_categorical_forms`).
  - `mlx_random_permutation(n[, key])`: a permutation of 1 to n, **one-based int32**.
    `mlx_random_permutation(x[, dim, key])`: `x` with its slices along `dim` in a random order, along the last
    dimension by default (MLX's first axis), so the columns of a matrix are permuted whole.
- **Dtypes** (MLX 0.32.4). The real samplers draw float32 by default and take the 16-bit floats. float64 is
  refused by `mlx_random_uniform`, `mlx_random_gumbel` and `mlx_random_truncated_normal` on either device (a
  stop: "[uniform] Unsupported type" on the CPU device, "float64 is not supported on the GPU" there); `mlx_random_normal` and `mlx_random_laplace` give float64 on the CPU
  device, the float32 draw widened. `mlx_random_randint` takes the integer dtypes and bool. The unsigned results
  of `mlx_random_bits` and a key are device-only dtypes (section 5): convert with `mlx_astype` to copy them out.
- **Devices.** With one key the CPU and the GPU gave the same sample to the last bit for the uniform, the normal
  and the Laplace distribution, and to one or two units in the last place for the Gumbel and the truncated
  normal; the library promises determinism per device, not identity between devices.
`unit_random` checks the keys, shapes, dtypes, repeated draws, categories,
and permutations exactly. It compares sample moments and category frequencies
with their theoretical values across three seeds on both devices. Moment
checks use five standard errors. The normal sampler's complex64 case is
outside that test coverage.

## 14. Function transforms, functions in files, compilation controls

A transform takes an `mlx_function` (section 11) and differentiates the graph its callback builds; the callback
rules of section 11 hold unchanged. **Positions among a function's inputs are one-based.** A derivative has the
Fortran shape of what it is a derivative with respect to.

### Values and gradients

`g = mlx_value_and_grad(f[, argnums])` (or `call g%new(f[, argnums])`) is a
`type(mlx_grad_function)`, a counted handle like `mlx_function`. `call g%apply(inputs, values, grads[, status])`
returns every output of `f` in `values` and, in `grads`, the gradients of the **first** output, which must be a
scalar (rank 0), with respect to the inputs at the positions `argnums` (the first input by default), **in the
order of `argnums`** (MLX returns them in the order of the inputs; the wrapper puts them back). The other
outputs are carried along without a gradient. A position below 1 stops when the function is made (the guard
`guard_grad_argnums`); a position beyond the inputs, a repeated one, a first output that is not a scalar and a
failing callback are found at the application and return through `status`, with both lists unallocated and MLX
usable.

### Jacobian products

`call mlx_vjp(f, primals, cotangents, outputs, vjps)`: the outputs of `f` on `primals` and the
products of the transposed Jacobian with the cotangents (one per output, of its shape): one array per input.
`call mlx_jvp(f, primals, tangents, outputs, jvps)`: the products of the Jacobian with the tangents (one per
input): one array per output. These two take no `status` (five dummies): a failure, the callback's included,
stops, after the C call has returned. MLX pairs the cotangents with the outputs that are not results of
`mlx_stop_gradient`, in order. Both may be called from inside a callback, for a derivative of a derivative.

### Gradients through merge

The branch `merge` does not take still enters the gradient, as its slope times a
zero cotangent, so where that slope is not finite the gradient is NaN although the value is finite: the gradient
of `sum(merge(log(x), 0., x > 0.))` at an element x = 0 is NaN (and 0 at x = -1), with MLX 0.32.4 on the CPU and
the GPU. Masking the argument as well, `sum(merge(log(merge(x, 1., x > 0.)), 0., x > 0.))`, keeps the branch
not taken finite, and the gradient there is 0. `unit_transforms` (`test_merge_gradient`, per device) holds both.

### Custom derivative rules and checkpoints

`g = mlx_custom_vjp(f, vjp)` replaces the vector-Jacobian product of
`f`. The checked callback `vjp(primals, cotangents, outputs, vjps, status)`
allocates and fills one `vjps` entry per input. A different count returns an
error status.

`g = mlx_custom_function(f[, vjp][, jvp])` can also replace the Jacobian-vector
product. Its checked callback is `jvp(primals, tangents, argnums, jvps, status)`.
`argnums` gives the one-based input positions for the tangents. Return one
`jvps` entry per output. MLX 0.32.4 fails to validate an oversized result
list. An omitted rule uses MLX's derivative. A custom JVP still requires
MLX to differentiate the underlying graph in forward mode. A custom VJP
supplies the reverse derivative itself.

A function with a custom rule or checkpoint must return at least one output.
`g = mlx_checkpoint(f)` recomputes intermediates during differentiation.
These wrappers preserve the values of `f` and share its callback and trace
count. A callback can build and apply these wrappers, but only
`apply(..., status=)` provides a checked exit. Errors in the unchecked
constructors and in `mlx_vjp` or `mlx_jvp` can stop under C++ frames.
Custom `vmap` rules are outside the Fortran interface.

`mlx_stop_gradient(a)` holds `a` constant in derivatives.
`call mlx_depends(inputs, dependencies, outputs)` returns the inputs as
arrays that evaluate the dependencies as well. An empty input list stops.

### Exporting and importing functions

Use `call mlx_export_function(file, f, inputs[, shapeless, status])` to
save the graph traced from the example inputs. By convention the file
ends in `.mlxfn`. A shapeless trace can serve different extents with
the same ranks and dtypes.

For several signatures in one file, use
`e = mlx_function_exporter(file, f[, shapeless])` or
`call e%new(file, f[, shapeless, status])`. Opening the exporter
truncates the file. Each `call e%apply(inputs[, status])` writes a trace
before returning. A duplicate signature is refused. After an application
fails, every copy of the exporter refuses further writes. Export to a
new path and rename it after all traces succeed.

Use `g = mlx_imported_function(file)` or `call g%new(file[, status])`
to open the file. `call g%apply(inputs, outputs[, status])` returns an
error when no signature matches. Callers pass the same Fortran shapes
as before export. The file describes the graph and can be used in
another process without the original Fortran callback.

MLX 0.32.4 records each operation's device in the file. The tests cover
imports on the same device. This version does not serialize custom
derivative rules or checkpoints. Export graphs without those wrappers.
The Fortran interface takes positional array lists rather than mlx-c's
keyword dictionaries.

### Compilation controls

Compilation controls affect the process. `call mlx_disable_compile()` makes every function compiled from
then on run its callback at each call (it stays so after compilation is enabled again; a function compiled
before is not affected), `call mlx_enable_compile()` restores MLX's default, and
`call mlx_set_compile_mode(mode)` takes a member of `MLX_COMPILE_MODES` (`%disabled`, `%no_simplify`,
`%no_fuse`, `%enabled`); another value stops (the guard `guard_compile_mode`). `%no_simplify` and `%no_fuse`
each switch one stage off and leave the other on; MLX reads them at a function's first trace.

- **Lifetime.** `mlx_grad_function`, `mlx_function_exporter` and `mlx_imported_function` are counted handles:
  assignment shares, `kill` is idempotent, finalization releases, each is one object in `mlx_live_count()`, an
  empty one may be copied and killed anywhere and a live one only from the submitting thread; the unsupported
  forms of section 3 apply. A gradient function keeps what it needs of `f`, which may be killed first.
- **Devices and kinds.** A transform runs where the callback's operations run. float64 derivatives exist on the
  CPU device; a derivative through an operation MLX computes in float32 there (section 5) has float32 accuracy.
`unit_transforms` checks derivatives against closed-form double-precision
references and checks argument order, custom rules, lifetime, and failure
paths. Its `export` suite checks round trips for fixed-shape and shapeless
functions, failures through `status`, and how compilation settings affect
tracing. The `mlx_depends` coverage checks its outputs, without checking
whether the dependencies themselves execute.

## 15. Fused layers

MLX's `fast` functions other than the custom kernels of section 12 compute what a network layer computes, as one
fused node on the GPU where MLX has a kernel for it and as an ordinary graph of several nodes otherwise (on the
CPU device always). They act along MLX's last axes, which are Fortran's first dimensions: **features lie along
dimension 1 and, where there is a sequence, positions along dimension 2**; the further dimensions are batches.

- `mlx_layer_norm(x[, weight, bias, eps])`: `(x - mean)/sqrt(variance + eps)` along dimension 1, the variance
  divided by the extent, then times `weight` and plus `bias` when given, rank-1 arrays of that extent.
  `mlx_rms_norm(x[, weight, eps])`: `x/sqrt(mean(x**2) + eps)` along dimension 1, then times `weight`. `eps` is
  real32, 1e-5 when absent (mlx-c has no default; this is the usual one).
- `mlx_cross_entropy(logits, targets)`: for `logits` (classes, ...) and integer `targets` (...) holding
  **one-based** classes, `log(sum(exp(logits))) - logits(target)` for each distribution along dimension 1, with
  `targets`' shape, float32 whatever the logits' kind; no mean is taken. A class is shifted in the graph and not
  checked against the extent, as every index.
- `mlx_rope(x[, spec, offset, freqs])`: the rotary position embedding of `x` (features, positions, ...), rank 3
  or more. Pair p of the first `spec%features` elements of dimension 1 (even; all of them by default) is
  rotated by the angle `(t - 1 + offset)*scale/frequency(p)` for position t along dimension 2, with
  `frequency(p) = base**((p - 1)/pairs)`: a pair (x1, x2) becomes (x1 cos - x2 sin, x1 sin + x2 cos). The pairs are elements (p, p + pairs), or the neighbours (2p - 1, 2p)
  with `spec%traditional`; elements beyond `features` are left alone. `type(mlx_rope_spec)`: `features` (0: all),
  `traditional` (false), `base` (10000), `scale` (1), `offset` (0). The offset is a count of positions before the
  first, not a position: position 1 has angle 0 with offset 0. `offset=`, an integer array of rank 0, or of rank
  1 with one value per element of the last dimension, replaces `spec%offset`; another rank-1 extent stops (the
  guard `guard_rope_offset`: MLX 0.32.4's GPU kernel reads one value per batch from any rank-1 offset, also from
  one of a single element; reported to the MLX team). `freqs=`, one per pair, replaces the base: they
  are what the angle is **divided** by, as `frequency(p)` above, not multipliers.
- `mlx_scaled_dot_product_attention(queries, keys, values[, spec, mask])`: for `queries` (d, lq, heads, batch),
  `keys` (d, lk, heads, batch) and `values` (dv, lk, heads, batch), all of rank 4, the result (dv, lq, heads,
  batch) is `r(:, i, h, b) = sum over j of softmax_j(scale*dot(q(:, i, h, b), k(:, j, h, b)))*v(:, j, h, b)`.
  `type(mlx_attention_spec)`: `scale` (an allocatable real32: not set is `1/sqrt(d)`, and any value that is set
  is used, zero and negative included), `causal` (false: with it query i attends the keys `j <= i + lk - lq`; a
  query with no such key, when lq > lk, gets the mean of the values), `force_fused` (false: with it MLX's fused
  kernel is demanded, and the call stops where there is none: on the CPU device always (the guard
  `guard_fused_on_cpu`), and on the GPU unless d is one MLX has a kernel for, 64 for one). A boolean `mask(j, i, ...)` keeps key j for query i; a real or
  integer one is added to the scores and must be of a kind that promotes to the operands' (a float64 mask with
  float32 operands stops). It broadcasts to (lk, lq, heads, batch) with leading dimensions aligned, so a (lk, lq)
  mask serves every head and batch and a (lk, lq, heads) one every batch. A mask with `causal` stops (the guard
  `guard_attention_mask`). The keys and the values may have fewer heads than the queries, a divisor of their
  number (MLX's grouped form; not tested). mlx-c's `sinks` argument is not offered.
The binding does not expose `mlx_fast_gated_delta_update`. Its recurrent
state and array layouts need a separate Fortran contract.

- **Devices and kinds.** Each runs on both devices (`force_fused` excepted). With float64 operands on the CPU
  device the results are float64 with float32 accuracy (measured with MLX 0.32.4: 1.2 to 2 float32 epsilons for
  the normalisations and the rotary embedding, 1e-8 for the attention; section 5); the cross entropy is float32.
  An optional array that is given must be live: an empty one stops (the guard `guard_optional_empty`).
The `fast_layers` suite compares the layers with double-precision Fortran
references at four float32 epsilons, relative to `max(1, abs(reference))`.
It exercises the optional parameters and requests the fused attention
kernel on the GPU at 64 features.

## 16. Streams, device availability and Metal capture

- A stream is a device's queue of work. `type(mlx_stream)` is a counted handle on one (assignment shares, `kill`
  is idempotent, finalization releases; MLX keeps the stream itself). `mlx_new_stream(device_type)` makes a new
  stream on `MLX_DEVICES%cpu` or `%gpu`; `mlx_default_stream(device_type)` is the device type's default stream
  **as it is now**, on the calling thread. **Operations take no stream argument:** they run on the default stream
  of the default device. `call mlx_set_default_stream(stream)` makes a stream the default of its device, for the
  operations built from then on; to put the first default back, take it with `mlx_default_stream(device_type)`
  into a variable **before** setting another, and set it again afterwards. Neither constructor takes a status: on
  an MLX that cannot use a device type, a stream on it stops, so ask `mlx_device_is_available` first.
  Thread-local and thread-unsafe streams are not offered (one submitting thread).
- `mlx_synchronize` is a generic: `call mlx_synchronize([status])` waits for the work queued on the **current
  default stream** of every device type that has a device (the default device's first), and
  `call mlx_synchronize(stream[, status])` for one stream's. Work queued on a stream that is no longer a default,
  or never was, is waited for through its handle.
- `mlx_device_is_available(device_type)` says whether MLX has the backend of a device type and that backend has a
  device (the CPU always; the GPU on an MLX built with Metal, on a Mac whose session has a Metal device, or built
  with CUDA, in a session that sees a CUDA device).
- `call mlx_metal_start_capture(path[, status])` and `call mlx_metal_stop_capture([status])` record the GPU's
  work in a trace for Xcode. Metal grants a capture only to a process started with `MTL_CAPTURE_ENABLED=1`;
  otherwise the start is refused with a status ("Capture layer is not inserted"). The gate tests the refusal; a
  capture opened in Xcode is checked by hand.

## 17. Arrays in files, and the text of a graph

### Array layout on disk

A Fortran array of shape `(m, n)` has shape `(n, m)` in a NumPy reader.
Fortran element `(i, j)` is NumPy element `[j-1, i-1]`.
Loading through `mlxf` restores the Fortran shape.

`call mlx_save(file, a[, status])` evaluates the array and writes NumPy
format 1.0. It adds `.npy` when needed. Pass the full name to
`a = mlx_load(file[, status])`. The header stores the reversed shape
and normally uses `'fortran_order': False`. MLX can write a column-contiguous
view without copying by using `True` under its reversed shape. It can
also use `True` when the order is immaterial.

### Lazy reads

`mlx_load`, `mlx_load_safetensors`, and `mlx_load_gguf` read the header
first. They read the data during evaluation. Evaluate the arrays before
rewriting or deleting the file. The loaders build their work on the CPU
default stream, and either device can use the result. A CUDA GPU can
require a transfer.

### Named array formats

`call mlx_save_safetensors(file, names, arrays[, metadata, status])`
writes named tensors and optional string pairs in `metadata(:, i)`.
Trailing blanks in names are trimmed. Duplicate names are refused before
the write. The corresponding load returns tensors sorted by name and
metadata sorted by key. `mlx_save_gguf` and `mlx_load_gguf` use the same
named-array interface without metadata. The saves add their format
suffix when needed.

| Format | Dtypes accepted with MLX 0.32.4 |
| --- | --- |
| NumPy | All, with float64 on the CPU. |
| safetensors | All except float64. |
| GGUF | int8, int16, int32, float16, and float32. |

The library rejects an unsupported dtype before writing. Pass `status`
to recover from invalid names, missing files, failures to write, and
other checked errors. A failed load leaves its array empty or its lists
unallocated.

### Replacing a checkpoint

The array saves validate the request and evaluate the arrays before
replacing the destination. The destination must be a regular file
owned by the caller, with a single link, or a new file in a writable
directory. For a symbolic link, save to the target path.

The writer creates a temporary sibling in the destination directory,
writes the complete file, preserves the previous permission bits if
replacing a file, then renames the sibling over the destination. A
reported failure leaves the previous file intact and removes the
temporary file. File metadata such as extended attributes and ACLs
is outside the replacement guarantee. The save does not call
`fsync`, so this is a guarantee about returned failures. A crash or
power loss can leave a temporary sibling. For function exports, which
write in place, see section 14.

`unit_io` checks format and round-trip behavior, exact named contents,
and replacement failures including write and rename errors.

### Compatibility with older files

Each `test/golden/mlx-<version>/` directory contains six array files and three
function files as hexadecimal text, 32 bytes per line. The `golden` and
`golden_functions` suites read every directory through the public loaders.
They check exact Fortran shapes, dtypes, and values, and both outputs of
each saved function on known inputs.

The suite also writes the array fixtures using the current MLX. NumPy writes
must match the recorded bytes. For safetensors and GGUF the suite checks
exact names, shapes, dtypes, and values, and the metadata of safetensors.
Their writers can store tensors in a different order. Function files are
judged by their outputs since their serialized bytes can vary by process.

At a dependency pin change, add the set with
`mlxf_test_exec golden=test/golden` and keep the earlier sets.
A run fails if the current MLX has no golden directory. A file is limited
to 16 KiB and a set to 64 KiB.

### Printing arrays and graphs

`call mlx_print(a[, name, unit, limit, status])` evaluates the array
and prints `[name: ]<dtype> (<Fortran shape>)`. The default unit is
standard output. Ranks 0 and 1 use one value per line. Rank 2 prints
rows and columns, and higher ranks print labelled matrices in
Fortran element order. `limit` defaults to eight and limits the
displayed rows, columns, and matrices. An array with no elements
prints only its header.

Float16, bfloat16, and float32 print with nine significant digits and
float64 with 17. Complex values print as pairs, integers in full
including the uint64 range, and booleans as `T` or `F`. Values are
right-aligned and separated by one blank. Invalid handles and limits
below one return argument errors through `status`. A closed unit or
failed write returns a file error. Evaluation failures keep their
own error class.

Use `mlx_print_graph(arrays[, file, status])` for one line of text per
operation and `mlx_export_to_dot(file, arrays[, status])` for Graphviz.
Both show the reversed shape used by MLX.

## 18. Distributed computing

- `g = mlx_distributed_init([backend, strict, status])` returns `type(mlx_group)`, a counted handle on the group
  of the processes this one was launched with, through `backend`: `'any'` (the default), `'ring'`, `'jaccl'`,
  `'mpi'` or `'nccl'`. A process that no backend launched gets a group of one, or, with `strict=.true.`, a
  status. `mlx_distributed_is_available([backend])` says whether MLX has the backend.
- **Ranks are one-based:** `g%rank()` runs from 1 to `g%size()`, and the `dst` and `src` of a message are such
  ranks (a rank below 1 stops: the guard `guard_send_rank`). `g%split(color[, key, status])` is the sub-group of
  the processes that give the same color, ordered by key (absent or negative: by the rank each has here). MLX's
  ring and jaccl backends refuse a split (MPI splits), as does a group of one: a status.
- The collectives are nodes of the graph, evaluated like any array; `group` is optional, MLX's default group
  when absent: `mlx_all_sum(x[, group, status])`, `mlx_all_max`, `mlx_all_min` (elementwise over the members),
  `mlx_all_gather(x[, group, status])` (the members' arrays joined along the **last** dimension, MLX's first
  axis, in the order of the ranks), `mlx_sum_scatter(x[, group, status])` (the sum, of which each member keeps
  its share along the last dimension, whose extent the group size must divide). Messages:
  `mlx_send(x, dst[, group, status])` (the result is `x`, sent when it is evaluated),
  `mlx_recv(shape, dtype, src[, group, status])` with a Fortran shape, `mlx_recv_like(x, src[, group, status])`.
- **Devices.** MLX exchanges on the CPU only (its distributed operations have no GPU implementation), so the
  nodes are built on the CPU's default stream whatever the default device, and their results are used from there
  by operations on either device.
- With `status`, what MLX refuses when the node is built returns a status and an empty array; what fails in the
  exchange fails the evaluation (section 6). On a group of one the collectives return their operand and a
  message is refused ("Cannot send to a singleton group"), as is a split. MLX's ring backend builds a
  `mlx_sum_scatter` node and refuses it at evaluation ("[ring] sum_scatter not supported", MLX 0.32.4 and 0.33.0):
  on the ring the scattered sum is a status, never a result.
- The gate (`unit_distributed`) tests the group of one. Two processes on one Mac through MLX's ring backend are
  the named-only sub-suite `distributed_ring`, run by hand (the command and the host file are in the parity
  plan's Progress); nothing of it is gated.
