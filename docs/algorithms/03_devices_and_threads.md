# 3. Devices, streams, threads and processes

MLX runs an operation on its CPU device or its GPU device. A Fortran program that uses the library is
usually also an OpenMP program, and the cryo-EM code it was written for runs as several processes that
share one GPU. This page explains the rules that make the three levels safe.

## Devices

- **The MLX a program runs on must be the one the library was built against.** The build records MLX's version,
  and the library's first call in a process compares it with the version of the MLX actually loaded. If they
  differ (a Homebrew upgrade under an installed library, or another `MLXC_ROOT`), the program stops there with
  a message naming both versions and asking for a rebuild: the binding was generated from the build's headers
  and its behaviour measured on that MLX. `mlxf_build_description()` names the version built against,
  `mlx_runtime_version()` the one running.
- The default device is MLX's: the GPU when one is present. `mlx_set_default_device` changes it. Nothing falls
  back silently from one device to the other.
- **Use the CPU device for float64.** A float64 operation built on the GPU stops. On the CPU, check
  [calculation precision](../reference/binding_contract.md#storage-dtype-and-calculation-precision)
  for the operation. FFTs use single precision even with float64 input.
- A few operations MLX implements on the CPU only (factorisations, inverses, eigenvalues, solvers); the library
  always runs those on the CPU's default stream, whatever the default device.
- Metal on macOS and CUDA on Linux both need a visible GPU even for CPU allocations. A CPU-only
  build works without a GPU. Check `mlx_device_count(MLX_DEVICES%gpu)` before allocating. On CUDA the
  count follows `CUDA_VISIBLE_DEVICES`, and the program needs the NVIDIA driver library to load.

## Streams

A stream is a device's queue of work. Operations take no stream argument: they run on the default stream of
the default device. A program that wants its own queue makes a stream and sets it as its device's default;
`mlx_synchronize(stream)` waits for one stream's work. This keeps every operation's dummy list the intrinsic's
and keeps the common case free of a parameter few programs need.

## One submitting thread

Graphs are built and evaluated from one thread, the program's initial thread. Every public procedure opens with
an entry check before it looks at an operand. In an OpenMP build that check refuses a call from any other thread
of a parallel region, at any level of nesting, and stops the program with a message. The initial thread may call
the library inside a region, where it is thread 0 of every enclosing level, while the other threads of the team
do host work.

Why so strict: MLX keeps its default streams and its global random key per thread, so work built on
another thread would run on other queues and draw from another key than the program expects, and the
library's registry of handles is shared state. A stop at the first call from another thread makes that a visible
error instead of a quiet difference.

For an OpenMP program, separate preparation from submission.

- Have the team prepare disjoint regions of ordinary Fortran arrays.
- Synchronise before the initial thread submits the batch. Wait for evaluation and copy-out
  before workers use the result.
- copy derived types that hold *empty* handles inside a region (the assignment and release of empty handles
  touch no shared state).

Keep live handles out of `firstprivate`. A bitwise copy gains no reference. GNU Fortran 16.2
drops private copies without finalizing them. If a compiler does finalize a copy, the guard
stops a worker thread. On the initial thread the release can invalidate the original handle.

## Processes that share one GPU

Each process owns its own handles, queued work and buffer cache. Budget memory across
all processes on the device. Time the full pass through the slowest process, including
host work competing for memory bandwidth. A single-process rate cannot predict that time.

[SIMPLE's route selection and memory budget](../guides/simple_gpu.md#decide-what-runs-on-the-gpu)
show one application of these constraints.

## Where to read the rules in full

The [binding contract](../reference/binding_contract.md#7-devices-threads-precision) describes
device selection, streams and the threading guard. The [quickstart](../guides/quickstart.md#obligations-and-what-is-enforced)
lists what the caller must check.
