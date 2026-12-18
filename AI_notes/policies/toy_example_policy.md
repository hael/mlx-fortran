# Toy example policy

A toy is a small implementation of a SIMPLE calculation. It serves two purposes.
It tests a proposed use of MLX against an independent reference, and it shows where
that use would fit in SIMPLE. A useful toy follows SIMPLE's names, data conventions,
and call order closely enough that a maintainer can compare the two directly.

## 1. Scope

Toys live under `src/test/toys/`. They model pieces of SIMPLE such as a calculator,
a strategy loop, or a reconstruction step. The MLX side uses the public `mlxf`
interface. Keep SIMPLE-specific types, constants, and names out of the library.

Keep each oracle separate from the toy. Write it in plain Fortran using double
precision, and derive its expected values independently from the mathematics.
The [test policy](test_environment_policy.md) describes how to judge the comparison.

## 2. The mirror rule

Use the same type name as SIMPLE, with `mlxf_toy_<stem>` for the module named
`simple_<stem>` in SIMPLE. Follow SIMPLE's division into submodules for the
parts the toy implements. For instance, `mlxf_toy_polarft_calc` implements
`polarft_calc`, with the corresponding memoization, block, and shift-map
submodules.

- Keep SIMPLE's procedure names and call order. The polar calculator loads
  references and particles, memoizes them, and then scores their pairs.
- Preserve the names, order, kinds, units, and meaning of the arguments you keep.
  A small record can stand in for SIMPLE's `parameters` or `builder` if it uses
  the same member names for the fields it reads.
- Keep SIMPLE's host layout and indexing. For example, the polar references
  have shape `(pftsz, kfromto(1):kfromto(2), nrefs)`, with the half selected by
  `iseven`. Address particles through `pinds` and express shifts in pixels of
  the box on which the shift matrices act. Convert to a device layout in the
  corresponding preparation step, such as memoization.
- A strategy driver calls the domain object. The calculator owns its references,
  particle memos, and workspace. Testers and benchmarks use the driver or the
  calculator's interface.
- Model one SIMPLE part per process, with an OpenMP team for host work and
  batches of particles. Submit MLX work from one thread outside any parallel
  region. Follow the [binding contract](../../docs/reference/binding_contract.md#7-devices-threads-precision).

Make ownership and data movement easy to inspect. A reader should be able to tell
how long a workspace lives, which arrays stay on the device, what gets copied back,
and where the host waits.

## 3. What stays different, and is declared

Use small fixtures and leave project files, command-line parsing, and image I/O
to SIMPLE. Keep the class members needed by the calculation. Device arithmetic
and layout may differ where the implementation needs them.

Use mlx-fortran's formatting, visibility, and warning rules. The arity exemption
for mirrored procedures is in section 7. In the toy's design note, list trimmed,
added, and changed members or procedures under **Differences from SIMPLE**.
Explain the reason for each difference, including changes to arithmetic and
arguments.

A toy may carry an alternative to a mirrored routine as a candidate for SIMPLE.
It lives where SIMPLE would hold it, its procedures are additions in the mirror
ledger, and it is judged beside the mirrored routine on the same inputs against
an independent oracle. The bars come from the mirrored routine's own spread over
seeds and are frozen before the alternative is built; a deliberately wrong form
must fail them. An alternative that fails is removed, and so is a device form
below 1.30 times its host form in the workflow.

An alternative that passes is applied to SIMPLE's CPU path: an optimization
found while optimizing mlx-fortran goes to SIMPLE, not only to the toy. It is
built in SIMPLE's routines and judged there by SIMPLE's tests and an A/B of the
workflow it changes; SIMPLE's read on real data is the verdict, since the toy's
judged set is synthetic. Once SIMPLE carries it, the toy's procedures move from
`addition` to their SIMPLE counterparts in the mirror ledger at SIMPLE's new
commit.

## 4. The mirror ledger and its check

Record each public type, type-bound procedure, and public module procedure in
[`scripts/toy_mirror.txt`](../../scripts/toy_mirror.txt). Give the toy module and
name, followed by either the SIMPLE counterpart or `addition` with a reason.
Tester entry points belong in the test registry. Put the SIMPLE commit in the
ledger header and keep code comments independent of commit IDs.

The `mirror` rule in `scripts/check_rules.py` checks that the ledger covers the
public names, that mirrored names and module stems match, and that every
addition has a reason. A device module named `mlxf_toy_<stem>_mlx` may mirror
`simple_<stem>` when the seam ledger classifies it as a device module.

## 5. Bringing a toy in

1. Pin the SIMPLE commit in the design note. Identify the classes and methods
   to model, what changes, and where the device work will live. Follow the
   [plan guide](../guides/how2write_agent_plans.md).
2. Implement the miniature in mlx-fortran. Use SIMPLE as a reference and
   reimplement the necessary behavior here.
3. Add the mirror and seam records with the code. Add the constructor, cleanup,
   and refusal checks to the `seam` sub-suite, and exercise the new class in the
   build without MLX.
4. Compare with the independent oracle under frozen bounds before timing either
   route. Keep the CPU and GPU workload comparable.

## 6. Existing code

The [kernel families note](../notes/completed/mlxf_kernel_families.md)
records the early polar and projector designs. The
[catch-up report](../notes/completed/mlxf_toy_catchup_report.md)
records later changes to bring the toys in line with SIMPLE. The
[algorithms pages](../../docs/algorithms/README.md) explain how the current calculations
work. The two ledgers are the inventory of current classes and their counterparts.

## 7. Names, arity and drivers

A mirrored procedure keeps SIMPLE's argument list even when it exceeds the usual
five dummy arguments. The `arity` check uses the mirror ledger to identify the
exemption. It also covers the corresponding glue procedure. Give additions a
spec type when they need more than five arguments. Toy tests stay in the
`unit_kernels` area.

Use a driver named after the strategy it models. Examples include
`eul_prob_tab%fill_tab_range` for the dense table, the `eul_prob_tab_neigh`
extension for neighborhood matching, `cartft_pose_opt` for Cartesian refinement,
and `pftc_shsrch_grad` for continuous polar searches. `eul_prob_tab` also
carries SIMPLE's map path (the screen's pool, the searches in their cells, the
refined entries) with `pftc_shsrch_grad`'s alternating search and
`minimize_in_cell`; its deferred stages (`screen_batch`, `refine_batch`) are
additions. Keep a parent's components
accessible where an extension in another module needs them. Other callers use
the bindings. Record batch methods and drivers without a SIMPLE counterpart as
additions.

### Connected workflows

`hybrid_cycle` has no single SIMPLE class as a counterpart. It models the
portion of a refinement iteration that prepares references, matches and refines
particles, accumulates planes, and solves the PCG system. It calls the existing
toy calculators and records what passes between them. Keep the handoff explicit,
including the starting pose, shift removal before forming the planes, and packing
the open accumulators in the layout the PCG consumes. The driver has no MLX state.
Its calculators select their own backend and both routes use the host PCG
accumulation. Its fixture comes from the independent hybrid oracle.

## 8. The integration shape

The toy must compile both with and without MLX. Follow SIMPLE's separation of
host code and optional device work. Classify every non-tester toy file in
[`scripts/toy_seam.txt`](../../scripts/toy_seam.txt). The `seam` rule checks
the resulting file boundaries.

| File class | What belongs there | Dependency rule |
| --- | --- | --- |
| Host | Parent module, host submodules, and driver | Compiles without MLX names or device modules. |
| Glue | Submodule named `<host unit>_mlx` | Imports `mlxf` and device modules only in its `#ifdef USE_MLX` branch. |
| Device | Workspace, kernels, or an engine on device vectors | May import `mlxf_toy_device_work` and, for a device module `<stem>_mlx`, its own host counterpart `<stem>`. Keep other host toy modules out. |

### Ownership and dispatch

- Store device state in one allocatable polymorphic component of type
  `class(device_work)`. The component may hold an array of workspaces.
  Set up the workspace in `new` and release it in `kill`.
  `mlxf_toy_device_work` defines the abstract type and its deferred `kill`
  binding. Each holder calls `kill` on every workspace before deallocation.
- Pass shared device objects across class boundaries as `class(device_work)`.
  A receiver uses `select type` and reports a refusal if the object is of the
  wrong type. The projector bank and the device PCG operator use this interface.
- Declare private glue procedures named `<procedure>_mlx` in the parent's
  interface block headed `MLX`. Keep MLX types out of the interface. The host
  method dispatches with a guarded call such as `if( self%l_mlx ) call <name>_mlx(self, ...)`.
- Give each glue file one `#ifdef USE_MLX` branch and a matching `#else`
  with stubs that set the status and report `built without MLX`.
  `mlxf_test_exec` defines `USE_MLX`. Only glue files test it.
- Where a host engine and a device engine sit beside each other, keep their
  interfaces and outcomes aligned. The PCG engines both use
  `pcg_solver_outcome` and report a refusal without changing the solution.
  A caller that needs both `pcg_solve` procedures renames one on import.

### Choosing and checking a backend

Choose the backend in `new` from `parameters%l_mlx`, which defaults to true.
Each class needs a working host route. Write it in plain Fortran with OpenMP,
following SIMPLE's single-precision work and double-precision finishing steps
where applicable. Use single-precision FFTW for transforms that need it, and
report the missing dependency before using a fixture that requires it.
Reject device-only settings on the host route. Refuse a host-only method on the
device route with a message that names the host route: the device makes no scan
at a shift, so the alternating search and the search in a cell refuse there.

The host route is the CPU case of the [workflow comparison](../../docs/algorithms/13_cpu_and_gpu.md).
Its times describe the toy. Record any arithmetic difference that could matter
when comparing it with SIMPLE. For example, Cartesian Euclidean host blocks use
compensated float32 sums over 64 pixels with double accumulation between blocks.
SIMPLE uses an OpenMP SIMD reduction inside each block. The difference is
recorded in the mirror ledger.

When ordering is part of the contract, check it independently of timing. The
PCG reconstruction's batch walk gives the bytes of a serial reference written
after SIMPLE's own at every supported team size and range layout, and the
density's shell sums are added in one order whatever the team.
A pose or continuous solve must preserve its result across the batch and team
settings covered by its repeatability tests. The host shift maps give the bits of
a team of one from a team of four, and the driver's deferred screen and
refinement give the inline path's bits. Consult the algorithms pages
and each toy's tester for its fixtures and bounds.

### Building without MLX

Run `scripts/check_toy_offstate.sh`. It builds `test/offstate/` in Debug and
Release with no MLX modules, library, or `USE_MLX` definition. Its program tests
the host routes and asks each toy for the MLX backend so it can check the stub's
refusal. With `--exec <path-to-mlxf_test_exec>`, it compares the host tables
from both builds byte for byte. The release gate runs this check.

A new toy must have its ledger entries and its lifecycle and refusal tests
in the same change. The seam ledger has no pending exceptions for new code.
