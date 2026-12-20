# mlx-fortran

mlx-fortran is a modern Fortran interface to MLX, Apple's array framework for the unified CPU/GPU memory of
Apple silicon. It binds MLX's C API (mlx-c) and is meant for the public (MIT) and for SIMPLE, the cryo-EM package
it was started for. It is a small library with one target, a generated C layer and a hand-written Fortran layer.

## Where the decisions are

<!-- house:block Where the decisions are -->
These instructions bind every agent and every developer. `CLAUDE.md` and `.github/copilot-instructions.md`
only point here. The passages between `house` marks, like this one, are the same in SIMPLE, XEMA and
mlx-fortran: their text is in `scripts/house/agents_blocks.md`, SIMPLE holds the master copy, and the static
gate fails on an edit made here.

A policy states the contract the code keeps, this file states how work is done, and a skill is the summary
for a kind of task. Where a skill differs from the other two, they hold, and the difference is a defect to
fix first. Where a document differs from the code, find out which is wrong before you change either.

The documentation has two areas, one per reader (`scripts/house/documentation_policy.md`). `AI_notes/` is the
record the agents keep for each other and the maintainer: `policies/` (the contracts), `specification/` (the code
as built, with `architecture_principles.md`, the register of the rules the three share), `notes/` (one note per
piece of work) and `guides/`. Work that needs a design before code gets one living note with the contract, the
plan, the review findings and the validation criteria. `docs/` holds the pages for people. A change users can see
is written for both: in full in the record, in `docs/` as a user needs it.
<!-- house:end -->

- `AI_notes/README.md` is the map of the record. `AI_notes/specification/architecture_principles.md` says what was
  adopted, adapted or rejected of SIMPLE's and XEMA's rules, and why.
- `AI_notes/policies/` holds the contracts, indexed in its `README.md`. The binding contract is a page for users,
  `docs/reference/binding_contract.md`; `backend_consistency_policy.md` is the strategy Mac and NVIDIA share.
- A result that moves a measured number updates the page under `docs/` that states it.
- `AI_notes/notes/planned/apple_questions.md`: questions and reports for the MLX team, numbered, with a status;
  keep only unresolved material that needs the engineers' input, with concise evidence and reproducers. Resolved
  items, local remedies and development status belong in the owning plan or history, not this outgoing document.
  Keep existing question IDs; do not reuse retired numbers (1 through 44).

## Before editing

<!-- house:block Before editing -->
1. See where the tree is: `git --no-optional-locks status --short --branch` and
   `git --no-optional-locks log --oneline -10`. The maintainer's uncommitted work is in the tree: preserve
   it, and do not report it as yours.
2. Read the narrowest skill for the task, and the policy it names. For Fortran, read
   `scripts/house/fortran_policy.md` and the repository's modern-fortran skill.
3. Find the owner of what you change in the generated code map, then with `rg`. Do not guess ownership from
   file names.
<!-- house:end -->

4. Read the register, the binding contract, and the roadmap (`AI_notes/notes/planned/mlxf_roadmap.md`) with the
   plan it names for your item and the decisions of the design plan that plan cites by number.

## Use the repo skills

Skills live in `.claude/skills/` (a symlink to `.github/skills/`, shared with Copilot and Codex). `src/CLAUDE.md`
imports the shared Fortran policy and `mlxf-modern-fortran` when a file under `src/` is first read. Edit the
`SKILL.md`, never the importing `CLAUDE.md` (`scripts/house/check.py guide_imports` catches a broken import).

- `mlxf-modern-fortran`: this library's own Fortran rules; read its `references/testing.md` before touching a test.
- `mlxf-binding`: adding or changing a wrapper of an MLX operation.
- `mlxf-agent-runs`: a go on a batch of work, and preparing, launching, watching or reviewing agent runs.
- `verify`: building and running a change before it is handed over or committed.

## Structure

- The generated map, `AI_notes/specification/code_base_map.md`, has every folder and file. The layers, bottom up:
  `build/gen/`, written at build time and never edited (the `bind(c)` layer, by `scripts/gen_mlxc_bindings.py` from
  the mlx-c headers that are linked, and the build facts, `mlxf_build_info.inc`); `src/defs/`; the capability
  folders of `src/core/`; and `src/core/mlxf.f90`, the one re-export module and the only module file installed.
- `src/test/` and every `*_tester.f90` compile into `mlxf_test_exec` (`test/`), never into the library.

## Working rules

<!-- house:block Working rules -->
- Prefer the repository's existing patterns over new abstractions. Keep a change inside the part of the code
  that owns it: a narrow fix is not a refactoring.
- Before writing a helper, look for its owner and extend it. A second copy of a routine is a defect.
- A second code path for the same computation needs a measured gain above 30 %.
- Whether new behaviour sits behind an opt-in key, and what its default is, is decided case by case with the
  maintainer. Where there is a key, validate it and test both of its paths.
- Delete dead code when you find it, with the tests that exist only for it. That code is dead is proved by the
  compiler, not by a search.
- A generated file is never edited: change its generator or its input.
- Python that the build or the gate runs uses the standard library and nothing newer than 3.7.
- A rule that reading can check gets its check in the same change, with a planted violation shown to fail. The
  findings it still allows are counted in a ledger, and a count may only fall. A rule that holds for SIMPLE,
  XEMA and mlx-fortran alike goes into SIMPLE's `scripts/house/` and is copied from there.
- Never claim a result you do not have. Say what was built and run, with the results, and what is unverified.
<!-- house:end -->

## Rules of this repository

### The library

- Public names: MLX-specific types and procedures `mlx_<x>`; generics that extend Fortran intrinsics keep the
  intrinsic's name (`matmul`, `sum`, `exp`); modules `mlxf_<x>`; the generated layer `mlxc_<x>`. Users import `mlxf`.
- No SIMPLE type, constant or naming enters the library. SIMPLE is the first consumer and decides what is built
  first; the API stays general and grows only with a demonstrated need. The parity ledger
  (`scripts/mlxc_parity.txt`, rule `parity`) is that need for the mlx-c functions it lists as pending.
- The Fortran view is Fortran's: column-major arrays, 1-based dimensions, indices and positions. Translating to
  MLX's row-major, 0-based world is the library's job, never the user's.
- Every call of mlx-c checks its status; MLX's errors never exit the process from inside C++, and a procedure C++
  calls never stops. Only the program's initial thread calls the library, also inside an OpenMP parallel region.

### Mac and NVIDIA

- They share the MLX implementation strategy under `AI_notes/policies/backend_consistency_policy.md`. Changes
  outside kernels go into the common path and are validated on both backends; the 30 % rule does not authorize a
  platform-specific pipeline fork.

### Settings

- The library reads no environment variable of its own. MLX's are MLX's: the library reads `MLX_ENABLE_TF32` and
  `MLX_PTX_CACHE_DIR` to describe the run, and sets the latter in `mlx_set_kernel_cache_dir`.
- A script's settings are its arguments (`key=value`, as `scripts/run_workflow.sh`; CMake's options as
  `-D<option>=<value>` to the compile scripts); no script reads an environment variable of its own, and the
  variables of others a script may read are listed in rule `scriptargs`.

### Runs

- After the maintainer says go, the work continues until the batch is done: a decision with a recommendation is
  taken and recorded, never asked; a finished run is fetched, rebuilt and reported in the turn it ends; no machine
  with work waiting is left idle (skill `mlxf-agent-runs`).

## Fortran conventions

<!-- house:block Fortran conventions -->
`scripts/house/fortran_policy.md` is the rule set of the three repositories; `src/CLAUDE.md` loads it with the
first Fortran file a session reads. The static gate holds its rules on imports, visibility, the `!@descr:` line,
references in comments, forbidden forms, the order of optional arguments and the layout of declarations. No check
holds these:

- Stateful types have `new` and an idempotent `kill`. Constants are written in CAPITALS.
- Fortran does not short-circuit: a guard and the access it protects never share one expression.
- Run the repository's formatters on every Fortran file you touched, and on no other.
<!-- house:end -->

This library's own, with the rest in `mlxf-modern-fortran`:

- At most five dummy arguments per procedure (a spec type beyond); list arguments are arrays of handles; no function
  reference inside an array constructor of handles (gfortran never finalizes it).
- A type holding an MLX handle has `new`/`kill`, a `final` procedure, and a defined assignment that adds a reference.
  A derived type with an allocatable handle component assigns that component explicitly (gfortran skips the defined
  assignment there).
- Optionals are passed by keyword; no `==` on reals.
- The formatters are `scripts/restyle_fortran.py`, which runs the shared one, and `scripts/format_use_blocks.py`.

## Building and testing

<!-- house:block Building and testing -->
- Building and testing are part of the work, not left for the maintainer. Long runs go in the background.
- `scripts/check_tree.sh` is the static gate: every check that needs no compiler, in seconds. Every build
  script runs it first and stops on a broken rule, and `.github/workflows/static_gate.yml` runs it on every
  push. Run it before you hand work over.
- A test can fail, and its failure reaches the exit status. Expected values come from outside the code under
  test, seeds are fixed, and tests leave no files behind. The number of test processes is budgeted: add checks
  to an existing suite before adding a process. `test_environment_policy.md` is the rule set.
- A check that comes with a fix is shown to fail without it.
- A warning is fixed in the code, never silenced. `compile_time_policy.md` is the rule set for targets, flags
  and imports.
<!-- house:end -->

- The skill `verify` has the steps of building and testing a change. Debug and the gate after every step; Release
  and the gate before a handover, with zero warnings in both.
- Do not claim a GPU test passed unless its output on a machine with a Metal device was observed.

## Version control

<!-- house:block Version control -->
- Git is read-only by default: `status`, `log`, `diff`, `show`, `blame`, `grep` and `ls-files`, with
  `--no-optional-locks`. Never `stash`, `checkout`, `switch`, `restore`, `reset`, `clean`, `merge`, `rebase`,
  `cherry-pick` or `revert`, not even for a moment: a `stash` has undone uncommitted work before.
- Leave every change unstaged in the working tree, where the maintainer reviews it, and say which changes are
  ready. A rename or deletion the change needs is done with plain `mv` or `rm`, or described for the maintainer.
- Commit only when the maintainer asks for that commit. Add the paths it covers by name, never with a wildcard
  or `-A`, and never the maintainer's own `.claude/settings.json` unless asked. Write no attribution line.
- A commit an agent makes ends with a `Review-before-push:` line: `none`, or what the maintainer has to read
  before pushing and why (a boundary moved, a decision the request did not settle, a change users see, a check
  weakened; `scripts/house/push_review.md`). Work handed over unstaged carries the same judgement in the hand-over.
  `scripts/house/push_review.py list` shows the marks of the commits not yet pushed.
- Never push. An unattended run never commits.
<!-- house:end -->

## Maintaining these instructions

<!-- house:block Maintaining these instructions -->
After a significant task, propose a small update where a pattern or a trap is worth keeping: a contract in its
policy, a way of working here, a summary in the skill, the reason in the register, with a check where reading can
check it. Edit a skill only when the maintainer asks for it or approves it. Keep the texts short and true to what
the repository does; dates, measurements and rejected alternatives belong in the records, not here.
<!-- house:end -->

- A rule this library alone has gets its check in `scripts/check_rules.py`.
