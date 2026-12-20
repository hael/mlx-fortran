---
name: mlxf-modern-fortran
description: "Use when editing mlx-fortran's Fortran code (src/, test/): the house layout and visibility rules (taken from SIMPLE and XEMA), use-block form, naming, lifecycle, finalizers and the handle-copy restriction, C interoperability with mlx-c (bind(c) interfaces, handles by value, pointer views, callbacks that never stop), errors and the hard-error status, real comparisons, the traps that have bitten, compile-time rules, comments, threading, warnings, and the scripts that check all of it before handover."
---

# Modern Fortran in mlx-fortran

Read `scripts/house/fortran_policy.md` first: the rules the library shares with SIMPLE and XEMA (modules, exports,
names, lifecycle, optional arguments, forms not written, comments, OpenMP, compiler traps). This skill adds what is
the library's own, under the same headings. Where each rule came from and why it holds is
`AI_notes/specification/architecture_principles.md`; `scripts/check_tree.sh` checks what reading can check.

## Files and modules

- Prefix `mlxf_`. **Capability folders, one library target.** `src/core/<capability>/` (`runtime/`, `array/`, the
  operations, FFTs, ...) holds a capability's modules and their testers; a new folder gets an `.inf`, never
  a CMake target. The implementation submodules of a large type are `<module>_<part>` by concern (XEMA's search
  engine; `mlxf_array`: lifetime, evaluation, elementwise, closure; `mlxf_transfer`: copy, borrow). A helper one
  submodule needs is a plain procedure local to it; one two submodules need is a separate module procedure with its
  interface in the parent and its body in a submodule.
- No module-level mutable state beyond the register's list (the handle registry, the last error, the
  initialisation flag; the test library's totals and its random sequence): `check_rules.py`, rule `state`,
  with its ledger.

## Imports and exports

- **Every library module (src/core) restricts.** Only `mlxf.mod` is installed; the restriction keeps the internal
  surface explicit. Test code may use either form.
- `use` blocks have one form: `only:` in one column (intrinsic statements whose heads reach past it share a
  column of their own), continuation under the first name, one statement per module per run, module-scope
  runs ordered by layer: intrinsic, the generated `mlxf_c_*`, `src/defs`, `src/core`, `src/test`.
  `scripts/format_use_blocks.py` writes the form and checks it in the static gate.
- **Exported = defs, local = stay:** what another module imports is declared in `src/defs/mlxf_defs.f90`. The defs
  module is public by default, lists every name it imports in a `private ::` statement, holds no procedures and
  imports only the generated layer. Import a constant from `mlxf_defs`, never through a module that re-exports it
  (test code imports it through `mlxf`, as users do). A test constant or record shared by test modules goes to
  `src/test/framework/mlxf_test_defs.f90`. `check_rules.py`, rule `defs` (constants and behaviourless types).
- **Where a type or constant lives**, in short (the register, section 2, has the reasons):
  - a class, with type-bound procedures or private components, stays in the module that implements it;
  - a behaviourless record that another module builds or reads goes to defs;
  - a constant another module needs, or that two modules declare alike, goes to defs;
  - a tunable goes to defs even when one module reads it: a tolerance, a calibration constant, a seed, a
    budget, a sweep grid, a tile plan, a constant mirrored from SIMPLE;
  - a logic table stays: fixture shapes, poses, candidate lists, stage orders, capacities, formats;
  - a name no other module imports is private, also in a parent whose submodules use it.
- `mlxf` is the one re-export module; no library module imports it; test code (kernels, benchmarks,
  testers of the public surface) imports it as a user would.

## Names

- Public MLX types and procedures `mlx_<x>`; generics that extend an intrinsic keep its name and semantics;
  the generated layer's entities `mlxc_<x>` bound to `mlx_<x>`.
- An enum-like family is one derived-type named constant, plural, with a component per code
  (`MLX_DEVICES%gpu`, `MLX_DTYPES%float32`), declared in `mlxf_defs`, so that a variable holding one code
  (`device`, `dtype`) never shadows it.

## Types and lifecycle

- `kill` is idempotent by an `exists` guard.
- A type owning what Fortran does not manage (every MLX handle) declares `final` delegating to `kill`
  (final dummies are `type`, not `class`); allocatable-only types get no finalizer.
- A handle type's copy is its type-bound defined assignment (`impure elemental`, left side
  `intent(inout)`), which adds a Fortran-side reference in the registry.
- **gfortran (16.2 and earlier) skips that assignment for allocatable components** when it copies an
  enclosing derived type, and `allocate(source=)` never calls it. A derived type with an allocatable handle
  component (scalar or array) defines its own assignment that assigns those components element by element
  (the pattern is in `docs/reference/binding_contract.md`), or is never copied by intrinsic assignment.
  No `allocate(source=)` or `mold=` on handle types; no array intrinsics (`pack`, `unpack`, `reshape`,
  `spread`, `transpose`, `merge`, `cshift`, `eoshift`) on arrays of handles.
- **gfortran mis-finalizes three more forms** (also 13.4): never a function reference inside an array
  constructor of handles (`[mlx_from(x), exp(a)]` leaks: rules `ctorcall` and `ctorexpr` check the repository's code; build
  the elements into variables, `call f([a, b])` is fine); never a whole-array assignment of a function result
  to an array of handles (`v = exp(a)` leaks; assign a variable, or element by element); never a
  self-assignment of a derived type holding handles (`w = w` releases its components first). Reproducers:
  `AI_notes/specification/compiler_issues/`. A defined-operator result inside a constructor (`[a*2.0, b]`) leaks the same way
  (rule `ctorexpr`: an element that refers to a handle is a bare designator); an overlapping section assignment of handles (`v(2:3) = v(1:2)`) stops as stale.

## Procedures

- **At most five dummy arguments** per procedure, in `src/` and `test/` (rule `arity`): one that needs more
  takes a spec type, a derived type holding the inputs, constructed and validated once and passed whole
  (SIMPLE's `opt_spec`). Exempt: the generated interfaces and `bind(c)` procedures whose signature C fixes.
- **List arguments are arrays of handles** (`type(mlx_array), intent(in) :: arrays(:)`), never lists of
  optional arguments.
- Optionals are passed by keyword at call sites; read `present()` once before a loop.
- Never `==`/`/=` on reals: tests use `bits_equal` (transfer-based) for storage identity and a tolerance for
  mathematics.

## Layout

- `use`, `implicit none`, the `public ::` block, `private` and module-level declarations sit flush left;
  only bodies under `contains` are indented, by four; inside a derived type `contains` is indented by two.
- Separate implementation procedures under `contains` with one blank line; put one on each side of a
  module-level `contains` and after a module-level type or interface block. Keep a type's following
  constant declaration together with that type. Separate the bodies of an interface block with one blank line (the formatter adds it).
- Pad the dummy list in **subroutine/function declarations**, including interface bodies:
  `subroutine apply( self, inputs, outputs, status )` and `function make( x ) result(r)`.
  Calls keep their own form: `call apply(self, inputs, outputs, status=st)`; empty lists stay `()`.
- Write `.not. x` and put a space after commas, including before a quoted argument:
  `call mlxf_fail(proc, 'message')`. Preserve the tight I/O unit/format separator `write(u,'(A)')`
  and assumed-shape declaration `(:,:)`. Blank lines contain no whitespace.
- `end do`; `select` arms (`case`, `type is`, `class is`, `class default`) sit four columns inside the `select`,
  their bodies four more.
- Declarations, imports and trailing comments: `scripts/house/declaration_layout.md`. Dense code, no gratuitous
  continuations or blank-line padding.
- Operators are type-bound generics (`pass(rhs)` for a scalar on the left). Intrinsic-name generics (`exp`, `sum`)
  are ordinary generic interfaces.
- After the last Fortran edit, run `python3 scripts/restyle_fortran.py FILE...` and
  `python3 scripts/format_use_blocks.py FILE...` on every touched file, including new/untracked files,
  parent interfaces, submodules and testers. Use the full restyle pass, which handles the forms above:
  `--ends-only` and `--case-indent` are limited repairs, not substitutes. Then run `scripts/check_tree.sh`, which
  checks both formatters on all Fortran files under `src/` and `test/` (`--check --tree`) without rewriting. Review
  the resulting diff against these conventions; a formatter pass does not replace that review. Recheck after any
  later edit. Rewrite only touched files, never the whole tree to clear an unrelated formatting finding.

## Errors

- One error module; every stop the library makes uses `MLXF_HARD_ERROR_STATUS`, so a test can tell the
  library's stop from a runtime failure.
- Operators and functions stop on errors MLX reports while building a graph (program errors); evaluation
  and data movement are checked procedures with an optional `status`.

## Comments

- Rejected alternatives, measurements and dates go to `AI_notes/history/`, never into code.

## OpenMP

- MLX graphs are built and evaluated from one thread, the program's initial thread. It may call the library
  inside an OpenMP parallel region; a public procedure called from any other thread of a team stops.
- Test code with OpenMP regions (a CPU consumer in a benchmark): also no allocation, object construction or `class`
  dispatch inside a region.

## Traps of the compiler

- The first build failed on `MLXF_VERSION_STRING` against `mlxf_version_string`: names that differ only in case.
- `-Wfunction-elimination` (Release) reports an impure function as a later operand of `.and.` or `.or.`, which with
  warnings as errors fails the build; make the function `pure` or call it in its own statement.

## C interoperability

- `bind(c)` interfaces to mlx-c live only in the generated layer (`build/gen/mlxf_c_*.f90`, written by
  `scripts/gen_mlxc_bindings.py`); libc entry points (`strlen`, `memcpy`, `posix_memalign`, `free`) only in
  `mlxf_libc` (rules `cbind`, `libc`). Adding a wrapper: the skill `mlxf-binding`.
- An mlx-c handle is a `bind(c)` type holding one `type(c_ptr) :: ctx`, passed with `value` where C takes
  it by value. `bool*` is `logical(c_bool)`; strings to C are `trim(s)//c_null_char`; strings from C are
  copied at once and the C object freed.
- A raw `type(c_ptr)` never leaves the module that obtained it. A Fortran pointer view of an MLX buffer is
  taken only after evaluation, of a row-contiguous array, and is valid until the next statement that
  assigns to, kills or ends the scope of its handle variable; it is never written through.
- Every mlx-c status is checked. **A procedure C++ calls (error handler, deleter, closure trampoline) never
  stops**: no `stop`, `error stop` or error macro inside a `bind(c)` procedure body (rule `cbstop`); it
  records and returns a status.
- Callbacks given to C are `bind(c)` module procedures (`c_funloc`) with their state in a payload.

## MLX traps that have bitten (device code)

- On the GPU the last bits of one row of a real transform (`mlx_rfft`, `mlx_irfft`) depend on the batch the row
  is in; on MLX's CPU device they do not. Where an entry must not depend on its batch (a replay bit for bit, a
  search answered alone or in a block), use the complex transform on the Hermitian extension: it cost under 1 %
  more where it was measured.
- MLX keeps the buffers of every shape it has met. A device stage whose tile shapes vary without bound grows the
  cache without bound, and two stages whose tiles share no shape hold each other's buffers. Give a stage a few
  fixed shapes (pad the last tile, round a count up to a granule), and between two such stages release the cache
  (`mlx_synchronize`, then `mlx_clear_cache`); the release costs the next stage its allocations again.

## Compile time

The rule set is `AI_notes/policies/compile_time_policy.md`: one library target; no per-file compile options;
flags only on `mlxf_build_flags`; module-level `use` lines only for what the module itself needs.

## Warnings

The tree builds with zero warnings in Debug and Release; fix the code, never silence the diagnostic.
`-DMLXF_WERROR=ON` turns warnings into errors (CI). For the mechanical classes:
`./compile_clean.sh 2>&1 | tee build.log`, then `python3 scripts/fix_warnings.py build.log` (dry run) or
`--apply`. Release (`-O3`) reports more than Debug, so both are part of warning hygiene.

## Testers

- Writing or editing a test: [references/testing.md](references/testing.md).
- A tester is `mlxf_<thing>_tester.f90` beside the module it tests, exporting only `run_all_<thing>_tests`
  (and the entry of a named-only sub-suite it owns, `NAMED_ONLY` in the registry), run from a row of
  `src/test/framework/mlxf_test_registry.f90`; `scripts/check_test_registry.py` holds rows, testers
  and CTest areas to each other.

## Building

`./compile_debug.sh` (bounds checks; `--traps` for floating-point traps) and `./compile_clean.sh` (Release)
build from scratch and run the fast gate (the static gate, then the tests); `./recompile.sh` rebuilds
incrementally. `build/bin/mlxf_test_exec test=list` lists the tests.
