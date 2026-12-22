# API Compatibility Policy

What a release of mlx-fortran promises the programs written against it, what it leaves to MLX, and how a change
that would break a program is announced. The behaviour itself is described in the binding contract
([the binding contract](../../docs/reference/binding_contract.md)); this page says which part of it a later release keeps.

## The API

The API is the set of public names of the module `mlxf`, the one module a program imports, with the behaviour the
binding contract gives them. That behaviour includes how a procedure reports a failure: where it takes a
`status`, the status is 0 on success and nonzero on a failure, with MLX's message in `mlx_last_error()`; where it
does not, the program stops with `error stop 86` (`MLXF_HARD_ERROR_STATUS`). A name that ends in `_checked`
(`mlx_from_checked`) is the form of a stopping procedure that returns a status for the failures a correct program
cannot rule out; the two are kept side by side, and neither changes how the other reports. A program that uses
only these names,
as the contract describes them, keeps building and keeps its meaning in every later release whose number differs
from its own in the last part only (0.x.y to 0.x.z); a release that raises x lists what it removed or changed
(below). What follows MLX is the exception.

## What follows MLX and is not promised

mlx-fortran runs MLX's operations, and some of what a program sees is MLX's. These are not promised from one
release to the next:

- **What the contract states as MLX's at a version.** Where the contract says "MLX 0.32.4 ..." (a precision, a
  refusal, a dtype an operation does not support), it describes that MLX, and a later MLX may behave otherwise.
- **Exact floating-point results** across MLX's versions, across the devices (CPU and GPU) and across builds. A
  result stays within the accuracy the contract and the tests state for it; its last bits may change.
- **The values of a random sample for a given key** across MLX's versions. Within one MLX the same key gives the
  same sample, on either device and in every build.
- **A function written to a `.mlxfn` file** read by another MLX than the one that wrote it.
- **Speed.**

## What is not the API

- Every module but `mlxf`: the library's own modules, whose module files are not installed.
- The generated layer that binds mlx-c (its `mlxc_` names and modules).
- The test library, the toy examples and the benchmarks under `src/test/`.
- What the scripts under `scripts/` print: their messages, tables and logs.

These may change in any release without notice.

## Release numbers

While the version is 0.x.y:

- **y grows** with a release that adds names or corrects behaviour that disagreed with the contract.
- **x grows** with a release that removes a public name or changes what one means. Its release notes
  (`docs/release_notes/<version>.md`) list every such name under the heading "Removed or changed", each with what
  to write instead.
- **No waiting period is promised** while the version starts with 0: a name may be removed in the next release
  that raises x, without an earlier release that warns of it.

## Files

`.npy`, safetensors and GGUF files that a release wrote are read by the later releases. The tests hold this with
files kept in the source tree, `test/golden/mlx-<version>/`, one set for each MLX a release has pinned: every later
build reads every set and finds the values it was written from. The set also holds function files (`.mlxfn`),
which are read the same way; their reading by another MLX is not promised (above), and a pin that no longer reads
them is a decision of that pin's release.

## The MLX and mlx-c of a release

Each release names the versions of MLX and mlx-c it was tested against: its release notes say them, and the build
pins them. A build against another pair is not covered by this page. A library built against one MLX stops at its
first call in a process that loads another, with the message `built against MLX <b>, running on MLX <r>; rebuild
mlx-fortran against the MLX in use`; the remedy is a rebuild against the MLX in use. mlx-c's own version cannot be
read at run time. The installed CMake package checks the version and the attention prototype
against the generated binding before linking. Moving mlx-c requires the same recorded source commits,
backend, recipe, patch digests and attention signature. Keep an unrecorded installation at its original
prefix or rebuild mlx-fortran. No header check can detect a swapped library under unchanged headers.

## How the promise is kept

When a release is tagged, `scripts/list_public_api.py --freeze` records its public names in
`scripts/public_api_released.txt`; the file does not exist before the first release. From then on the static
gate (rule `apicompat` of `scripts/check_rules.py`) fails when a recorded name is no longer public and the
release notes of the version being prepared, the version in `CMakeLists.txt`, do not list it under "Removed or
changed". `scripts/check_install.sh` compiles a program that imports every public name against the installed
package, so a name removed by accident fails there too.
