# Compile time policy

Keep the Fortran build small and predictable for developers and for projects that embed the library.
The rules come from SIMPLE and XEMA. Their rationale is recorded in the
[architecture principles](../specification/architecture_principles.md#6-building).

## Rules

### Targets, flags, and module files

- Build the library sources into one CMake target, `mlxf`. Put the test-only sources under
  `src/test/` and the colocated `*_tester.f90` files in `mlxf_test_exec`. Splitting the library into
  smaller targets can make CMake's Make generator wait for an entire target before starting work
  that needs only one of its modules.
- Give each Fortran target its own directory under `build/modules/`. Use the library's build
  interface to make its modules available to targets that link it. Install only `mlxf.mod`.
- Put compile options on the `mlxf_build_flags` interface target in
  [CompilerConfig.cmake](../../cmake/CompilerConfig.cmake). Keep options off individual library
  sources and leave the caller in control of the cached `CMAKE_Fortran_FLAGS*` values.
- Build Debug and Release without warnings. Use `MLXF_WERROR` to enforce this in CI. Fix warnings
  in the source. Reserve warning suppressions for compiler diagnostics that
  misidentify valid patterns used across the project. Explain each exception
  beside its flag. For example, GNU Fortran
  before 14.3 misdiagnoses assignments to allocatable components, so it alone has
  `-Wno-uninitialized`. The flags file also explains the general
  `-Wno-maybe-uninitialized` exception.
- Use `-O3` for Release. Require a runtime benchmark before adding a global optimization flag.
- Generate the `bind(c)` layer from the mlx-c headers selected for the build. Change the generator
  or its inputs when the interfaces need to change. Keep the generated files out of version control.
- The compile scripts use the available processors by default. Set `CMAKE_BUILD_PARALLEL_LEVEL`
  for a different default or pass `--jobs N` to override it for one build.

### Imports and implementation

- Use explicit `use ..., only:` imports. If a single procedure needs a name, import it there.
  Keep module-level dependencies focused so a change to an imported module affects as little of
  the build as possible.
- Re-export the public Fortran API through `mlxf`. Library code imports the module that defines
  each name. Test code uses `mlxf` when exercising the public API.
- Put a large derived type held inside another type in an `allocatable` component. Allocate it
  just before initializing it and deallocate it in `kill`.
- Keep library modules and submodules to 1,000 lines. Move implementation bodies into submodules
  grouped by concern before the parent exceeds the limit. The `size` check in
  `scripts/check_rules.py` records exceptions in `SIZE_LEDGER`.

## Measuring

Compare two clean builds on the same machine before claiming a compile-time improvement.
Use the same compiler, build type, test setting, and job count.

## The module map of the library

| Layer | Location and role |
| --- | --- |
| Generated C bindings | `build/gen/` contains the C types, one interface module per header, and the C signature classes. |
| Definitions | `src/defs/mlxf_defs.f90` holds the shared constants and vocabulary. |
| Runtime | `src/core/runtime/` owns errors, the handle registry, streams, devices, memory, and version reporting. |
| Arrays | `src/core/array/` owns the handle type, evaluation, transfers, and shared call helpers. |
| Operations | `src/core/ops/` contains the elementwise, shape, indexing, creation, sorting, and reduction wrappers. Other capability folders hold the specialized operation families. |
| User API | `src/core/mlxf.f90` re-exports the public names. |

The parent module holds the interfaces that callers compile against. Its submodules hold
implementation bodies, which lets callers reuse the same interface when a body changes.
See the [generated code map](../specification/code_base_map.md) for individual source files.
