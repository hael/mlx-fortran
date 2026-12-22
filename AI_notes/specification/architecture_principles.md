# Architecture principles: what mlx-fortran takes from SIMPLE and XEMA

The register of the house rules mlx-fortran inherits. SIMPLE (`~/src/SIMPLE`, at `5709265cb`) is the origin;
XEMA (`~/src/X`, at `7bd4ac73`) adopted SIMPLE's architecture item by item, added rules where SIMPLE had
learned the hard way, and checks most of them with scripts. Each item below is **adopt** (as is), **adapt**
(changed deliberately, with the reason) or **reject** (with the reason). Where SIMPLE and XEMA differ, XEMA's
later rule is the default unless a library's needs argue otherwise. The binding text is in `AGENTS.md`,
`scripts/house/fortran_policy.md`, the policies and the skills; this register says where each rule came from and why it holds here. When this file
and a skill disagree, the disagreement is a defect fixed first. Written 2026-11-20 on the owner's condition
for the first unattended run ("the necessary architectural guidelines imported from SIMPLE and XEMA").

## 1. What kind of code this is

mlx-fortran is a small public library, not an application: one library target, one test executable, no
command line, no project files, no domain layers. Rules about commanders, typed requests, `parameters`,
project ownership, streaming, consoles and campaigns (SIMPLE's `ui -> exec -> commander -> strategy` flow,
XEMA's `argv -> spec -> commander -> request -> service` flow) have no object here and are not imported. What
is imported is how Fortran is written, built, tested, checked, documented and handed over.

**Mac and NVIDIA share the implementation strategy** (owner, 2026-11-30, confirming the roadmap's decision
19). The purpose is one maintainable scientific implementation through MLX, with Metal/CUDA kernel
implementations and the platform plumbing they require. Improvements outside kernels apply to both backends;
NVIDIA-specific pipeline optimization is not a separate development track. The living rules, numerical
contract and validation requirements are in the
[backend consistency policy](../policies/backend_consistency_policy.md).

## 2. Modules, types and lifecycle

- **Adopt (both): naming and files.** Modules `mlxf_<x>`, file name equals module name, one module or
  submodule per file, first line `!@descr: <one line>`. Every directory holding
  Fortran carries a one-line `<dir>.inf` (both: `scripts/house/check.py descr`).
- **Adopt (XEMA): a module contains no entity of its own name.** Identifiers are case-insensitive; the
  scaffold's first build failed on `MLXF_VERSION_STRING` against `mlxf_version_string` (2026-11-20). Likewise a
  dummy that differs from an imported constant only in case shadows it: rename on import.
- **Every library module restricts.** Since 2026-12-17 this is the rule of SIMPLE, XEMA and mlx-fortran. It began
  here, adapted from XEMA's visibility by majority, which XEMA gave up for it. XEMA wrote no visibility
  statements in a module that exports most of what it holds, relying on every consumer's `use, only:`. A public
  library that installed its `.mod` files would make any public name of any module API; this one installs
  only `mlxf.mod`, and the restriction keeps the internal surface explicit all the same. Every module under
  `src/core/` declares one `public ::` block at the top followed by bare
  `private`, and never scatters `public` attributes (XEMA's form rule, kept). The generated layer and test code
  are not installed as API and may use the default. Users import `mlxf`.
- **Adopt (XEMA): one re-export module per layer, explicit `only:` lists.** `mlxf` is the one aggregator; no
  library module imports it; test code imports it as a user would. Only `mlxf.mod` is installed (owner's
  review of Phase 1, decision 41): no other module file reaches a consumer.
- **Adopt (XEMA, owner's review of Phase 1, decision 41): implementation submodules and capability
  folders.** A type with a large implementation is one parent module (the type, its generics, every
  procedure's interface) and submodules by concern, as XEMA's search engine; `mlxf_array` has five
  (lifetime, transfer, borrow, evaluation, elementwise), one type and one ownership implementation with
  private access inside the family. `src/core/` holds capability folders (`runtime/`, `array/`) of the one
  library target. Domain-driven design in proportion: stateless operations stay module procedures, codes
  stay constant vocabularies (decision 40), no object without state to own.
- **Adopt (both): lifecycle.** Stateful types have `new`/`kill` symmetry with an idempotent `kill` (XEMA's
  `exists` guard); value objects carry none. **Adopt (XEMA): finalizers on resource-owning types.** A type
  owning what Fortran does not manage (here: every MLX handle) declares `final` delegating to `kill`;
  allocatable-only types get none. Viable because the floor (GFortran 14) postdates GCC 13's finalization
  rewrite.
- **Adapt: handle copies.** XEMA's `copy` is a type-bound procedure; an MLX handle's copy is its defined
  assignment, which adds a Fortran-side reference (design plan, decision 8). gfortran skips that assignment for
  allocatable components of an enclosing type (`AI_notes/specification/compiler_issues/`), so such types assign their handle
  components explicitly; the handle registry turns a missed case into a diagnosed stop. **Widened (owner,
  2026-11-21, design plan decision 39)** after Phase 1's probes found three more gfortran finalization
  defects (also in 13.4): no function reference inside an array constructor of handles, no whole-array
  assignment of a function result to an array of handles, no self-assignment of a derived type holding
  handles. The first two leak where the registry cannot see it; `check_rules.py` checks the repository's own
  constructors (rule `ctorcall` for library functions by name, rule `ctorexpr`, 2026-11-22, for any element
  that refers to a handle and is not a bare designator: operator and generic results), and `mlx_live_count()`
  lets users assert a loop leaks nothing.
- **Adopt (XEMA): a type owns state or is a point of polymorphism**; otherwise procedures are module
  procedures named for what they act on.
- **Adopt (both): optionals.** A dummy is `optional` only if some callers omit it; `present()` is read once
  before a loop. **Adopt (XEMA):** optionals are passed by keyword at call sites.
- **Adopt (XEMA): constants in CAPITALS**, everything else lower case. **Adopt (XEMA): an enum-like family is
  one derived-type named constant, plural, with a component per code** (`MLX_DEVICES%gpu`,
  `MLX_DTYPES%float32`), whatever the number of codes, so that every family follows one pattern;
  mlx-c's enumerators in the generated layer stay as generated.
- **Adapt (XEMA's "no module-level mutable state, ever").** MLX itself is process-global (default device,
  allocator, compile cache) and the library's operators cannot take a context argument. The library's own
  process-global state is limited to the handle registry, the last error and the initialisation flag, each
  private to one module, single-threaded by the one-thread rule, and listed in `check_rules.py`'s `state`
  ledger; nothing else may be added without an owner decision. Test code's counters (the assertion totals)
  are the other ledger entry, as in XEMA, and with them the state of the test library's random sequence
  (`mlxf_test_random`, owner's go of 2026-11-30): it stands in place of the intrinsic generator's hidden state;
  and the record of the worst element a comparison found since the last assertion (`mlxf_test_utils`, owner's
  ruling of 2026-11-30), which a failing assertion prints, so that the many comparisons accumulated before one
  judgment keep their form.
- **Adopt (both): exported = defs, local = stay** (owner, 2026-11-21, reversing this register's first
  rejection). A named constant, a vocabulary or a behaviourless record that another module imports lives in
  `src/defs/`; one used only inside its module stays there, and a move happens on export, never in
  anticipation. One defs module, `mlxf_defs`, while the library is one bounded context; a test constant that
  several test modules share goes to `src/test/framework/mlxf_test_defs.f90` when the first one appears. **Adopt
  (XEMA): defs modules are public by default** (no visibility statement), **adapted** for an installed
  library: every name a defs module imports (the `MLXC_*` codes its vocabularies are built from) is listed in
  a `private ::` statement, so that its `.mod` re-exports nothing. Defs modules hold no procedures and import
  only the generated layer. **Adopt (XEMA): import a name from its declaring module** (`mlxf` re-exports the
  vocabularies from `mlxf_defs`). Checked: `check_rules.py`, rule `defs`, for constants and, since the review
  of run `mlxf_m1` (owner, 2026-11-22), for types, with an exceptions table for a name argued to stay with its
  owner (empty).
- **Where a type or a constant lives** (owner's review of run `mlxf_m1`, 2026-11-22, from XEMA's AGENTS.md
  "Refactoring and module housekeeping" and SIMPLE's `simple-modern-fortran` skill):
  - *A class stays with its behaviour* (both): a type with type-bound procedures or private components is
    declared in the module that implements it, named after it where the module is its own (SIMPLE), and so
    is a type shaped like a module's private state (XEMA). Never turn a class into a public record passed to
    free procedures (SIMPLE).
  - *A behaviourless record that crosses a module boundary goes to defs* (XEMA): inputs, results and specs
    that a class takes or returns, when another module builds or reads them. Checked.
  - *A constant another module needs goes to defs* (both), and so does one that two modules declare alike:
    a duplicate is an export written twice. Checked for imports; duplicates are a review item.
  - *Tunables go to defs even when one module reads them* (SIMPLE, `simple_defs_<domain>`): a number a
    maintainer is expected to tune or a plan freezes (a tolerance, a calibration constant, a seed, a memory
    budget, a sweep grid, a tile plan, a constant mirrored from SIMPLE's production code). XEMA's "local =
    stay" governs everything else: a module keeps its logic tables (fixture shapes, poses and candidate lists
    of a test fixture, stage orders, capacities, formats) and procedure-local values. A review item.
  - *Two exceptions stay with their owner* (XEMA's (a) and (b)): constants of the module's own type, and a
    module's closed identity vocabulary or algorithm constants.
  - *Public only when imported*: a name no other module uses is private, also in a parent module whose
    submodules use it (host association reaches private names).

## 3. Writing Fortran

- **Adopt (XEMA over SIMPLE): comments use `!`, never `!>`.** One or two lines of the non-obvious (ownership,
  units, an invariant, a why). **Adopt (both):** comments are self-contained; no dates, names, measurements,
  narration, review history or citations of plans and sections in code. The shared `descr` check limits the
  opening comment to six lines including the description. Put longer explanations in the relevant guide or
  design note and link from there to the implementation.
- **Adopt (SIMPLE; 2026-12-17): the declaration layout**, `scripts/house/declaration_layout.md`, in place of the one
  lifted from XEMA.
- **Adopt (XEMA): layout is checked, not argued.** `scripts/restyle_fortran.py` (the shared declaration layout,
  named ends, spacing; token-proof, per file) and `scripts/format_use_blocks.py` (`only:` in one
  column, one statement per module per run, module-scope runs ordered by layer: intrinsic, the generated
  `mlxf_c_*`, `src/defs`, `src/core`, `src/test`) run on every touched file before handover. The static gate
  checks both formats across the tree.
- **Adopt (both):** `use ..., only:` always, also in test programs; `implicit none` always; `if( cond )then`
  and `endif`; `select` arms four columns inside the `select`.
- **Adopt (XEMA): no `block`, no `goto`, no numbered labels, no `interface operator`/`interface assignment`
  blocks** (operators are type-bound generics, with `pass(rhs)` for a scalar on the left). Checked
  (`check_rules.py`, rule `layout`).
- **Adopt (both): error macros on one physical line**; a long message goes through a named variable. Checked.
- **Adopt (XEMA): never `==`/`/=` on reals.** Tests compare storage identity with a transfer-based
  `bits_equal` and mathematics with a tolerance. `-Wextra` brings `-Wcompare-reals`.
- **Adopt (XEMA): parenthesize `.eqv.`/`.neqv.` combined with `.and.`/`.or.`; Fortran does not short-circuit**
  (both): never a guard and the access it protects in one expression.
- **Adopt (XEMA): the traps that have bitten**, in the skill: `int(-128, int8)`; no `associate` over a
  parameter-array element under a runtime index; a deferred-length character is sized by assignment, never by
  `allocate` after an assignment (the scaffold's second bug, 2026-11-20); declaration initialisation implies
  `SAVE`; a component section of a record array passed to an array dummy is a hidden copy; gfortran never warns
  about an unused imported name.
- **Adopt (owner's house rule, 2026-11-21, decision 39; SIMPLE's `opt_spec` the precedent): no procedure
  has more than five dummy arguments.** One that needs more takes a spec type, constructed and validated
  once and passed whole. Exceptions cover generated interfaces, signatures fixed by C and the
  [mirrored toy interfaces](../policies/toy_example_policy.md#7-names-arity-and-drivers).
  Checked (`check_rules.py`, rule `arity`), in `src/` and `test/`.
- **Adopt (SIMPLE): no pointer result of a polymorphic type-bound function passed straight as an actual;
  a submodule never calls a private procedure whose body is in its module, plain or separate** (gfortran before
  16 does not link a plain one, gfortran 15 on Linux not a separate one either; a separate module procedure a
  module and its submodule share has its body in the submodule; `scripts/house/check.py submodule_linkage`).

## 4. C interoperability (new here)

Neither house binds a C++ library through a C API on this scale; these rules are mlx-fortran's own, written in
the style of the others and checked where reading can check them.

- `bind(c)` interfaces to mlx-c exist only in the generated layer; libc entry points only in `mlxf_libc`
  (`check_rules.py`, rules `cbind` and `libc`).
- A Fortran procedure that C++ calls (error handler, deleter, closure trampoline) never stops: no `stop`,
  `error stop` or error macro inside a `bind(c)` procedure body (rule `cbstop`).
- Every mlx-c status is checked; MLX's errors never exit the process from inside C++.
- A raw `type(c_ptr)` never leaves the module that obtained it.
- **New here (owner, decision 39): list arguments are arrays of handles** (`type(mlx_array), intent(in) ::
  arrays(:)`), never lists of optional arguments; a caller fills them element by element or writes a
  constructor of variables.
- **New here: the generated layer's types are one module** (`mlxf_c_types`) and its interfaces one module
  per header, because mlx-c's headers refer to each other's types in a cycle; a C type the generator's one
  mapping table does not map stops the build, and so does a difference from the independent prototype list.
- **New here (owner, 2026-11-23): parity with mlx-c is a goal.** SIMPLE's rule that code grows only with a
  demonstrated need still holds, and for a public library MLX's documented C API is that need: every mlx-c
  function has one line in `scripts/mlxc_parity.txt` (public, plumbing, internal, excluded with its reason,
  or pending in a phase of `mlxf_mlxc_parity.md`). Rule `parity` keeps the ledger equal to the headers and to
  what the library calls, and its pending count is a ratchet. Only two plumbing calls may be absent from
  the headers, `mlx_cuda_get_arch_list` and `mlx_metal_is_nax_available`. The generated features guard
  both imports and calls. Outside the ledger, no need, no wrapper.

## 5. Errors

- **Adopt (both): the mechanism.** One small error module, a dedicated hard-error status
  (`MLXF_HARD_ERROR_STATUS`, XEMA's 86) for every stop the library makes, so a test can tell the library's
  stop from a runtime failure.
- **Adapt (XEMA's abort-only-for-programming-faults):** operators and functions stop on errors MLX reports
  while building a graph. Checked procedures can report an evaluation or transfer failure through a status.
  Uploads allocate immediately, so `mlx_from_checked` lets a caller handle a refused allocation during
  construction and retry with a smaller batch.

## 6. Building

- **Adopt (both): GNU Fortran only, version floor 14, fail loudly; toolchain autodetect before `project()`**
  (SIMPLE's `AutoDetectGCC.cmake`, with each candidate actually searched).
- **Adopt (both): a missing dependency fails loudly too.** No `find_package(... REQUIRED)`: each miss (mlx-c,
  OpenMP, Python) is tested by its `_FOUND` variable and stops with what was searched and how to install it,
  never with CMake's list of config file names. `check_rules.py` (`findpkg`) checks it.
- **Adopt (both): the build provides its heavy dependency itself.** SIMPLE and XEMA fetch a pinned OpenBLAS (version
  and SHA-256) at the configure and build it quietly at the first build into `.deps`, outside `build/`; a user
  configures nothing. Here the configure needs the headers, so it builds the pinned MLX and mlx-c pair
  at configure time (`cmake/BuildMLX.cmake`, `scripts/build_mlx_deps.sh`). The default selects only the
  native backend. CPU requests the managed CPU build. OFF searches existing installations without
  building. A named `MLXC_ROOT` is exclusive, unless `MLXF_OWN_MLX` confines the parent to its managed
  pair. Equal version numbers can hide different attention signatures. The Metal probe and the
  dependency build share SIMPLE's selection rule. When the standalone Command Line Tools are
  selected and `DEVELOPER_DIR` is unset, use the standard Xcode installation for MLX alone.
  SIMPLE names
  the directory all of this goes to (`MLXF_DEPS_ROOT`; `check_rules.py`, `depsroot`, holds the CMake files and the
  script to that one setting), because an extracted archive is removed with the build tree it lies in; and the
  installed package records the mlx-c it was built with, so that such a parent names nothing either
  (`scripts/check_fetched.sh` is that parent). **Adopt (XEMA): the recipe beside the library.** XEMA writes the version and every flag that
  shapes its OpenBLAS beside the install and compares at every configure, so that a library built under another
  recipe, or before recipes were recorded, is built again without anyone knowing to remove `.deps`. Here the
  record is `<prefix>/mlxf_deps.txt` (the source refs and commits, backend, recipe, patches and attention arity), and the configure builds
  a checkout's own prefix again when it differs (`mlxf_refresh_prefix`). **Adapt:** the recipe is a number in
  the script, raised by hand, because the flags are the script's and not a list the configure holds; the build
  that was there is removed when the new MLX is built and not before (XEMA removes first), because a CUDA build
  can fail on the site's toolkit and the old one still runs; and an old recipe 2 record without
  the attention arity works in place after checking the actual header. Relocation needs both complete records.
  `check_rules.py` (`mlxpin`) holds the source refs together in CMake, the script and CI.
  Select mlx-c by full commit because its package version can describe two attention ABIs. The
  script's settings are arguments (`key=value`, as the workflow driver's), and so are every script's: none of
  the root's or of `scripts/` reads an environment variable of its own, only those of others, each listed with
  its owner (`scriptargs`); the compile scripts take CMake's options in CMake's own form (`-D<option>=<value>`).
  A name that was a setting before is refused when a caller still sets it (`scripts/mlxf_former_settings.sh`),
  because a default taken in silence builds or times something else than was asked.
- **Adopt (XEMA over SIMPLE): flags on an interface target, never forced into the cache**
  (`mlxf_build_flags`), so a consumer that embeds the project keeps its own flags. **Adopt (XEMA):
  per-library module directories** (`mlxf_add_library`): the library's modules and the test executable's
  modules live apart, so installing the library never installs a test module.
- **Adopt (XEMA): zero warnings in Debug and Release**, fixed in code; `-Wall -Wextra -Wimplicit-interface`;
  class suppressions only with a reason beside the flag (`-Wno-unused-dummy-argument`, `-Wno-intrinsic-shadow`,
  `-Wno-maybe-uninitialized` as in SIMPLE); `MLXF_WERROR` for CI; `scripts/fix_warnings.py` for the mechanical
  classes.
- **Adapt (XEMA's "no `-std=`"):** `-std=f2018` stays. XEMA rejects it because it disables GNU intrinsics XEMA
  uses; a public library uses none and should stay standard Fortran for its users and for flang later.
- **Adapt (XEMA's always-on FP traps in Debug):** traps stay opt-in (`MLXF_DEBUG_TRAPS`, SIMPLE's `--traps`).
  The floating-point environment the Fortran main program sets applies to MLX's C++ CPU kernels in the same
  process, which may legitimately produce infinities.
- **Adopt (SIMPLE): on macOS, Debug checks are `bounds,do,mem`**: GFortran 16's debug runtime has crashed under
  pointer checks on C-interoperable pointers.
- **Adopt (both): sources globbed with `CONFIGURE_DEPENDS`; thin compile scripts; the configuration summary;
  Python for the build and the gate is the standard library, 3.7 or newer.**
- **Reject (XEMA): `-funroll-loops`.** SIMPLE measured no gain; the Fortran side is glue.
- **Adopt (XEMA): an installable CMake package** (`mlxf::mlxf`, a config file): Phase 5 of the design plan.

## 7. Tests

- **Adopt (both): one test executable**, area suites as CTest entries, assertions whose failure reaches the
  exit status, expected values from outside the code under test, fixed seeds, tests leave nothing behind.
- **Adopt (XEMA): checks are free, processes are budgeted.** `MLXF_CTEST_BUDGET` in `test/CMakeLists.txt` must
  equal the registered count or configuration fails; it changes only with an owner decision or a plan that
  names the new entry.
- **Adopt (XEMA): failure paths as guard groups.** Where dying is the contract (a stale handle used, an
  operation on an empty array, a call from a worker thread of an OpenMP region), the test is a member of a guard group that
  `mlxf_test_exec expect_aborts <group>` runs in child processes, accepting only `MLXF_HARD_ERROR_STATUS`;
  never raw `WILL_FAIL`. The intended stop is the last statement the child can reach.
- **Adopt (XEMA): a new check is shown to fail on the previous tree** when it comes with a fix.
- **Adopt (XEMA): hermetic; both build types; an entry above 0.5 s in Release says why.** The fast label stays
  under SIMPLE's 60 s budget.
- **Adopt (SIMPLE): `scripts/check_test_registry.py`** holds the suite registry, the testers and the CTest
  areas to each other.
- **New here: devices.** Every operation test runs on every device present; GPU results are compared with
  tolerances; `MLXF_REQUIRE_GPU` (a compile definition of the test executable, not an environment variable)
  makes a missing GPU a failure. Three sessions are told apart (Metal with a GPU, Metal without one, a CPU-only
  MLX, on which the device tests run on the CPU), so that a runner without Metal still runs them.
- **New here (owner, 2026-11-30): test code draws from the test library's own generator**, never from the
  intrinsic `random_number`. The intrinsic's sequence belongs to the runtime library a program loads, and that
  is not always the compiler's own (Red Hat's toolset runs its programs on the system's older `libgfortran`):
  a seeded fixture is then other data, and the tolerances frozen on it judge what they were never calibrated
  on. `seeded_random` after `set_fixed_seed` (`src/test/framework/mlxf_test_random.f90`) draws the sequence the
  fixtures were calibrated with on every compiler; its tester holds it to known numbers, and rule `ownrandom`
  forbids the intrinsic's names under `src/` and `test/`.

## 8. The static gate

- **Adopt (XEMA): `scripts/check_tree.sh`**, every check that needs no compiler, in seconds, run first by
  `scripts/run_fast_gate.sh`: `house/check.py all`, `check_rules.py` (with ledgers that may only shrink),
  `check_test_registry.py`, `format_use_blocks.py --check`; untracked sources are a warning.
- **Adopt (owner, 2026-12-17): one set of checks for SIMPLE, XEMA and mlx-fortran.** `scripts/house/` is the same
  folder in the three repositories and SIMPLE holds the master copy; the check `house_copy` fails on an edit made
  here. `scripts/house_profile.py` (the import tiers, what is test code) and `scripts/house_ledger.txt` (findings
  still allowed, which may only fall) are this library's own. `scripts/house/gate.sh` is the frame of
  `check_tree.sh` in all three, and `.github/workflows/static_gate.yml`, the same file in all three, runs it on
  every push under Python 3.7.
- **Adopt (XEMA): every new rule a reading can check gets its check, with a planted violation shown to fail**
  (SIMPLE's plan standard says the same). Phase 1 added `arity`, `ctorcall` and, under `reexport`, the user
  module naming no `mlxc_` entity; `check_test_registry.py` also holds the guard groups to their CTest
  entries and the named-only sub-suites to their rows. The milestone-1 follow-ups added `ctorexpr`. Release
  hardening added `fortlsoff` (no editor side effects downstream), `devquery` (test code asks for the GPU only
  through the test library's three-session classification) and `docex` (the documents' Fortran is a verbatim run
  of a program the install check runs; every row of the quickstart's table has its evidence) and `cbsig` (the
  callbacks C++ calls keep C's passing modes), and the registry check requires each guard member's device. The
  first run on an NVIDIA card added `kcontract` (a kernel whose Metal source turns contraction off writes each
  multiply that feeds an add or subtract of its CUDA source as `__fmul_rn`, so that the two sources round alike)
  and `xfail` (the assertions a CUDA session expects to fail for a defect of MLX are a list that only shrinks,
  each line owned by an open numbered question). A suite that failed only when the CPU device alone was asked for
  added `devrestore` (a test procedure that selects a device hands back the one it found, since the suites of an
  area run in one process and the next one inherits the device).

## 9. Documentation and records

- **Adopt (SIMPLE): plans** in `AI_notes/notes/{planned,completed,rejected}` by
  `AI_notes/guides/how2write_agent_plans.md`; policies in `AI_notes/policies/` are the living truth.
- **Adopt (XEMA): a history lane.** `AI_notes/history/YYYY-MM.md` records owner decisions, delivered batches,
  negative results and overrides, newest first; rules go to `AGENTS.md`, the skills and the policies, never to
  the history.
- **Adopt (XEMA's two areas, owner 2026-12-17, shared):** the record agents keep is `AI_notes/`; the pages for
  library users, reviewers and contributors (the README and `docs/`) are plain language, describe what the library
  does now, and carry no dates, plans or record citations. The layout is `scripts/house/documentation_policy.md`,
  the same in the three repositories; until 2026-12-17 both lived in `doc/`, the pages for people in
  `doc/algorithms/` and beside it.
- **Adopt (owner, 2026-12-17): one instruction file.** `AGENTS.md` holds the instructions for every agent and
  developer; `CLAUDE.md` and `.github/copilot-instructions.md` point to it. Its headings, and the passages between
  `house` marks, are the same in SIMPLE, XEMA and mlx-fortran, and so is the Fortran policy
  (`scripts/house/fortran_policy.md`), whose last section lists where the three differ. Check: `instructions`.
- **Adopt (XEMA): an algorithms section for people.** `docs/algorithms/` (XEMA's `docs/algorithms/`): a README
  that explains the whole method for a reviewer, each section ending in links to one page per stage with its
  mathematics, and why each choice holds, including what was tried and lost. Adapted: the stages are the
  binding's mapping of Fortran onto MLX, the reference implementations of the toys, and the cross-cutting
  precision and determinism; every number carries its conditions and traces to a report, a plan's record or
  the code. No record labels and no broken links, checked by rule `human_docs`; a result that moves a measured
  number updates its page.
- **Adopt (both): generated references.** The [code map](code_base_map.md) comes from descriptions and
  folder files. The [API reference](../../docs/reference/api_reference.md) comes from declarations, comments
  and tested examples. The gate checks both against their sources.
- **Current status belongs to the owning plan.** The roadmap records priorities and decisions. The notes
  index routes readers to plans without duplicating their progress. The library's `docsync` check finds
  missing active entries, broken local file links in the record, missing public names in the area table
  and published coverage totals inconsistent with the parity ledger.

## 10. Agent workflow

- **Adapt (both): git is read-only for agents unless the owner asks for a commit**; all work stays in the
  unstaged diff by default. An interactive session commits when the owner asks for that commit (2026-11-27:
  "when prompted you should be able to do so"), adding only the paths it covers; it never pushes, and an
  unattended run never commits.
- **Adopt (both): the dev cycle is the agent's**: it builds Debug and Release and runs the gate itself (in an
  unattended run on its own copy; interactively through the build bridge), reports what ran, and never claims
  a result it does not have.
- **Adopt (XEMA): dead code is deleted when found**, and "dead" is proved by the compiler, not by a search
  (SIMPLE's `simple-dead-code`, XEMA's `xema-dead-code`); the probe script is deferred until the tree is large
  enough to need it.
- **Adopt (XEMA): the 30 % rule.** A second code path for the same computation needs a measured gain above
  30 %; the benchmarks compare formulations, the library and the kernels SIMPLE copies keep the winner.
- **Adopt (both): capturing lessons.** A recurring trap or safeguard becomes a rule in the skill or this
  register in the same batch, with its check where reading can check it.
- **Not imported (XEMA): `agent_cycle.sh` and the build watcher**; arun's runs and the build bridge serve the
  same purpose here.
