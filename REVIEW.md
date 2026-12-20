# Review instructions

mlx-fortran stands between a Fortran program and MLX. The worst a change can do here is hand a caller wrong arrays,
or end its process, while every test still passes. The rules are in `AGENTS.md`, the binding contract
(`docs/reference/binding_contract.md`) and `AI_notes/policies/`; this page only says how to weigh what a review finds.

## What Important means here

- A wrong translation between Fortran's column-major, 1-based view and MLX's row-major, 0-based one: an axis, a
  reversed shape or `order`, an index or a position, a triangle (binding contract, section 2).
- A handle leaked, freed twice or copied without its reference, or a pointer view that outlives its owner.
- An unchecked mlx-c status, a stop inside a procedure C++ calls, a call from inside an OpenMP parallel region.
- The Mac and NVIDIA paths diverging outside kernels and platform plumbing (`backend_consistency_policy.md`).
- A precision or determinism change that no test states, as a quantity that finishes in double moved to float32.
- A SIMPLE type, constant or name in `src/core/` or `src/defs/`, or an environment variable of the library's own.
- The generated C layer edited by hand, in place of a change to `scripts/gen_mlxc_bindings.py` or its inputs.
- A GPU result claimed without output from a machine with a Metal device, or with an NVIDIA card for CUDA.
- A check made weaker: a ledger count raised, a tolerance widened, a line added to `CUDA_EXPECTED`, a test removed.

## Always check

- A claim about behaviour names a file and a line. That code is dead is proved by the compiler, not by a search.
- A new or changed wrapper: its need is a line of `scripts/mlxc_parity.txt` or a step of the current plan, and its
  test runs on every device of `test_devices` and asserts its convention; a stop that is the contract has a guard.
- A type with an allocatable handle component assigns it explicitly: gfortran skips the defined assignment there.
- A new test: expected values from outside the code under test, tolerances frozen before the run they judge.
- A public name removed or changed: the release notes list it; before the first release no check holds this.
- A result that moves a measured number which a page under `docs/` states: the page changed too.

## Do not report

- What the static gate checks (`scripts/check_tree.sh`): the layout of declarations and `use` blocks, only-lists,
  visibility, the `!@descr:` line, comments that cite documents, import tiers, the order of optional arguments,
  forbidden forms, arity, constructors of handles, the entry call, the ledgers against the code, the test registry.
- Generated files: `AI_notes/specification/code_base_map.md`, `docs/reference/api_reference.md`, `build/gen/`.
- `scripts/house/`, a copy of SIMPLE's; third-party code under `.deps/`; anything in a build tree.

## Read before pushing

An agent that commits ends its message with `Review-before-push: none` or `Review-before-push: <what to read, and
why>` (`scripts/house/push_review.md`). The line tells the developer who pushes which commits need a person's
judgement, and a review that meets one of these in a change says so. Here it names:

- The API: a public name of `src/core/mlxf.f90` added, removed or changed, or a new pattern of naming.
- The binding contract: a change to `docs/reference/binding_contract.md` or to the behaviour it states.
- The generated layer: `scripts/gen_mlxc_bindings.py`, `scripts/mlxc_signatures.txt`, the pin of MLX and mlx-c.
- The parity ledger: a line of `scripts/mlxc_parity.txt` set to `excluded`, or a wrapper it did not ask for.
- Mac and NVIDIA: behaviour outside a kernel that depends on the backend, or a second code path kept for speed.
- The build: a target beside `mlxf` and `mlxf_test_exec`, a flag off `mlxf_build_flags`, a package file of `cmake/`.
- What SIMPLE relies on, its build following `main`: the installed package, `MLXF_DEPS_ROOT`, the lifetime checker
  `scripts/check_consumer.py`, the toys' ledgers `scripts/toy_mirror.txt` and `scripts/toy_seam.txt`.
- A changed check, ledger, policy or skill, and work not seen on a Metal or an NVIDIA device: say which.

## Cap the nits

Style, naming and wording are Nits. Report at most five Nits per review, the five that would help a reader most.
