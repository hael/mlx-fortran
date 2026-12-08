# 1. Handles, lifetime and errors

An MLX array lives in C++; a Fortran program holds a handle to it. This page explains how the handle's
lifetime follows Fortran's own rules for values, what the compiler does not do and how the library guards
against it, and how MLX's errors reach Fortran without ending the program from inside C++.

## Two layers

The library has two layers. The lower one is generated at build time from the headers of the MLX C API
(mlx-c) that are actually linked: every handle type, value struct, enumerator and `bind(c)` interface,
nothing written by hand. A second script, which shares no code with the generator, lists the prototypes of
the same headers, and the build fails unless the names the generator bound and the names it skipped together
equal that list: a function cannot be dropped silently. The upper layer is hand-written Fortran: the array type,
its operators and generics under the intrinsics' names (`matmul`, `sum`, `exp`), and the translation of
[page 0](00_fortran_view.md). Users import one module, `mlxf`.

Generating the lower layer means the binding follows the C API that is installed, not one that was current
when the code was written; a changed prototype is a build error, not a silent mismatch at run time.

## A handle behaves like a value

`type(mlx_array)` holds a private handle and a serial number. A registry maps each live MLX object to its
serial and a Fortran-side reference count:

- a new array is registered with count 1;
- assignment, a type-bound defined assignment, shares the object and adds one;
- `kill` and the type's `final` procedure subtract one, and the last release frees the MLX object.

So `b = a` costs nothing (the arrays share an immutable MLX object, as MLX's own arrays do), function results
can be used in expressions and as arguments, and a handle that leaves scope releases its object. A declared,
never-assigned array is empty: releasing it does nothing, and using it in an operation stops.

The serial number exists for one reason. A copy made without the defined assignment (below) shares the
object without counting it. When the counted owners release the object, the copy's next use must not reach
MLX, which may have reused the address for a new object. The serial makes that reuse detectable: the copy's
use stops with "stale mlx_array", and its finalization frees nothing. Such a copy never frees twice and never
reaches MLX after its object is gone.

## What GNU Fortran does not do, and the guard

Some forms skip the defined assignment or the finalizer in GNU Fortran 16.2 and earlier, each reproduced
apart from MLX in the repository:

- a function result inside an array constructor of handles, `[a, exp(b)]`, is never finalized, so its object
  leaks;
- a function result assigned to a whole array of handles, `v = exp(a)`, leaks the same way;
- an allocatable handle component copied by its derived type's intrinsic assignment is a bitwise copy;
- `allocate(source=)`, and array intrinsics such as `reshape` or `pack` on arrays of handles, are bitwise
  copies.

The bitwise copies are caught at run time by the serial, as above. The two leaks the registry cannot see, so
they are caught before run time: the library installs a checker (`check_consumer.py`, Python's standard
library only) that reads a program's sources and reports each unsafe form with its line and its safe spelling
(name the result first, `t = exp(b)`, then `[a, t]`; assign arrays of handles element by element). A CMake
function runs it on a target before the target builds. The same analysis, as rules of the repository's static
gate, keeps the forms out of the library itself. `mlx_live_count()` remains the check of record at run time: a
loop that leaks shows a growing count.

These are compiler defects, and no test pins them: a compiler that fixes one must not fail the build.

## Errors never leave C++ as an exit

MLX reports an error by calling a handler. The default handler of mlx-c prints and exits the process, which a
scientific program cannot accept from a library. mlx-fortran replaces it with one that records the message
and returns. What happens next depends on when the error occurs:

- **While a graph is built** (a shape mismatch, a float64 operation on the GPU, a bound outside an array), the
  error is a program error: the operator stops with `error stop 86` and a message naming the procedure.
- **At run time** (evaluation, copying out, files, devices, memory limits, the application of a callback or a
  kernel), the procedure is *checked*: it takes an optional `status`, returns it, leaves the message in
  `mlx_last_error()`, and MLX stays usable. An evaluation that needs a buffer beyond the device's limit returns
  a status, and the same graph at a smaller batch then evaluates.

One step of building a graph is not lazy: an upload allocates its array at once, so it can fail for a reason
the program cannot rule out, the allocator refusing the array. That one step has a second form,
`call mlx_from_checked(x, a, status)`, which returns a status where `mlx_from(x)` stops and leaves `a` as it was.
Which steps need such a form was measured, not assumed. The 35 procedures a first consumer's device code calls
were each run, on the GPU and on MLX's CPU device, under four forced conditions: an upload beyond the
allocator's maximum buffer (62.6 GB on an M5 Ultra with 96 GB), a memory limit set below the arrays' size, the
GPU asked of an MLX built without one, and a custom kernel whose source does not compile. Only the upload
stopped while a graph was built. A computed array beyond the maximum failed at its evaluation, with a status and
the class memory; the kernel failed at the first evaluation of its result, with the compiler's message; the
absent GPU was refused when it was selected; and the memory limit refused nothing, on either allocator: it is a
guideline, and unified memory pages before it fails. So on a Mac each of these failures now arrives as a
status, and a stop while a graph is built is a program error. On an NVIDIA card the four conditions have not
been run.

A program that has another route when the GPU cannot be used asks once, at its start, with checked calls only:
does a GPU device open (`mlx_device_count`), can it be selected, does it take an upload and evaluate a small
product, does its driver compile and run a small kernel. `test/consumer/mlxf_example_errors.f90` holds that
sequence as one procedure, with what to print when the answer is no.

Beside the message, `mlx_last_error_class()` says what kind of failure it was, so that a program can react
without reading text: a refused argument, memory, something the device or MLX cannot do, a file, a callback,
or an error of MLX's own (a member of `MLX_ERROR_CLASSES`). The status keeps its value; the class is a second
question asked after it. MLX hands its handler a message and nothing else, so the class of MLX's own errors is
read from the message: its allocators' messages mean memory, and the message mlx-c raises after a callback
failed means a callback. Any other message of MLX's is just MLX's. A failure the library finds itself is
given its class where it is detected.

A procedure that C++ calls (the error handler, a buffer's deleter, the trampoline of a Fortran callback)
never stops: it records and returns, because unwinding a Fortran `stop` through C++ frames is undefined.
Fortran callbacks of `mlx_function` follow the same rule by contract: they return a status.

## Five dummies, lists as arrays

Two shape rules of the public interface come from the same aim of predictable use: no public procedure takes
more than five dummy arguments (a spec type beyond that, as for custom kernels), and a list of arrays is an
array of handles, `call mlx_eval([a, b])`, never a list of optional arguments.

## Where to read the rules in full

Lifetime, the unsupported forms and the checker's coverage are in the binding contract,
[doc/policies/binding_contract_policy.md](../policies/binding_contract_policy.md); what a program must do is
summarised in the [quickstart](../quickstart.md) and in the guide to the installed package,
[doc/how2s/how2use_installed.md](../how2s/how2use_installed.md).
