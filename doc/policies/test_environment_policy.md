# Test Environment Policy

What a test is in mlx-fortran, where it goes and what runs when. A short version of SIMPLE's test policy
with XEMA's test-admission rules (`doc/architecture_principles.md`, section 7) and the rules a library on two
devices adds. The rules in short, for writing a test, are in
`.github/skills/mlxf-modern-fortran/references/testing.md`.

## 1. The environment

One test executable, `mlxf_test_exec`, built by every compile script unless it is given `--exclude-tests`
(CMake option `BUILD_TESTS`, default ON). It compiles the test-only sources (`src/test/` and every
`*_tester.f90`); the library `mlxf` never contains them. Every test is reached through
`mlxf_test_exec test=<name> [suite=<sub-suite>]`; `test=list` lists what exists.

The test-only tree, `src/test/`, has four folders, each with its `.inf`: `framework/` (the assertions and the
summary, the suite registry, the test definitions, the NaN-safe reductions, the ABI probe of the generated layer),
`toys/` (the opaque device state and the seam tester, and one folder per toy: `polar/`, `projector/`, `recon/`),
`oracles/` (the independent double-precision references the toys and benchmarks are judged against) and `bench/`
(the benchmarks). Module names do not carry the folder; a library module's tester stays beside it under
`src/core/`. No Fortran or C file sits at the top of `src/test/`.

| label | entries | when | what |
| --- | --- | --- | --- |
| `fast` | one `unit_<area>` per area, and the guard groups | every compile script, between build and install | unit tests: hermetic, in-process (guard groups: one child per member), one thread, seconds |
| none | `bench_<x>` | by hand | benchmarks: measure-only modes, and accuracy modes that hold frozen gates too large for the fast gate; never registered with CTest |

**The fast gate is part of the build.** `scripts/run_fast_gate.sh` runs between `make` and
`make install`: first the static gate `scripts/check_tree.sh` (`check_descr.py`, `check_rules.py`,
`check_test_registry.py`, `check_guide_imports.py`, `check_submodule_linkage.py`, `format_use_blocks.py
--check`, a warning for untracked sources), then `ctest -L fast` with half the cores, then
`ctest_budget.py`, which fails the build on a failed entry and only warns when the gate takes more than
60 s of real time. A failed gate installs nothing. Each fast entry has a 600 s CTest deadline and runs with
`OMP_NUM_THREADS=1`, `OMP_WAIT_POLICY=PASSIVE`, `OMP_THREAD_LIMIT=4` and `MLX_ENABLE_TF32=0`. Off macOS an entry
also runs with `TMPDIR=<checkout>/.deps/tmp`: MLX loads the CPU kernels of compiled graphs as shared objects from its
cache under `TMPDIR`, which a `/tmp` mounted `noexec` refuses, and there the caches outlive the compile scripts'
`rm -rf build`.

**What a CUDA session expects to fail is listed, and only shrinks.** `CUDA_EXPECTED` of `mlxf_test_defs.f90` has
one line per assertion that fails on a CUDA build of MLX for a defect of MLX: its suite, its message and the
stable exception number recorded below. On a CUDA build the test library prints
such a failure as `EXPECTED ON CUDA: ...`, lists it apart in the summary and does not count it as failed, and the
gate names it after its run; a listed assertion that passes there fails, with the instruction to delete its line.
On Metal and on a CPU-only MLX the list changes nothing. Only a documented upstream defect enters, never
a rounding miss of the library, and a tolerance is never the way out. Rule `xfail` of `scripts/check_rules.py`
holds every line to its own ledger, to a versioned exception awaiting local validation and to a message a tester has. `unit_core
suite=test_utils` tests which assertion a list owns.

An upstream release containing a fix and a successful run against that release are separate evidence.
Record the affected dependency, the upstream fix (or unresolved status), and local validation separately.
Source inspection alone does not close a device-specific exception. Correspondence with upstream is not
the exception ledger: it may omit resolved questions without weakening this gate.

**Random numbers are the test library's own.** A seeded fixture and the tolerances frozen on it are valid only
where the same numbers are drawn. The intrinsic `random_number` draws from the Fortran runtime library the program
loads, which is not always the compiler's own: a program built with Red Hat's `gcc-toolset` runs on the system's
`libgfortran` (GCC 8.5 on Red Hat 8), whose generator is another one, so every seeded fixture is other data there.
Test code therefore draws with `seeded_random` after `set_fixed_seed` (`src/test/framework/mlxf_test_random.f90`):
xoshiro256**, seeded and turned into reals as gfortran's library does from version 10 on, so that the fixtures are
the numbers their tolerances were calibrated on. An array is filled in array element order, and a draw before any
seed starts from a fixed one, so no test draws data that changes between runs. `unit_core suite=test_random` holds
the sequence to known numbers bit for bit, and rule `ownrandom` of `scripts/check_rules.py` forbids the intrinsic's
names (`random_number`, `random_seed`, `random_init`) under `src/` and `test/`. MLX's own draws
(`mlx_random_*`) take MLX's key and are not concerned.

**FFTW stays optional.** Hosted CI installs single-precision FFTW so the continuous-polar fixtures run.
Without FFTW, those fixtures report a skip before setup; the frame checks, oracle-fed solver checks and
assertions of the continuous evaluators' refusal still run. FFTW is linked only to the test executable,
never to the installed library. A missing optional dependency must not leave a test using a refused fixture.

**Checks are free, processes are budgeted.** A CTest entry is an isolation unit, not an assertion.
`MLXF_CTEST_BUDGET` in `test/CMakeLists.txt` must equal the registered count or configuration fails; it
changes only with an owner decision or a plan that names the new entry, recorded in `doc/history/`.

`unit_core`'s sub-suite `abi` is the ABI probe of the generated layer: the interfaces of `src/test/framework/mlxf_abi_probe.h`
are generated with the library's mapping table (`scripts/gen_mlxc_bindings.py --probe`, into `build/gen_test/`) and
its echo functions are compiled by Apple's clang (`xcrun clang`, the compiler of mlx-c; CMake's C compiler is GCC)
into an object of `mlxf_test_exec`; elsewhere than macOS by the build's C compiler, which reads mlx-c's headers as
system headers (GCC reports an unused static of `mlx/c/array.h`). Each of the 35 classes of argument and result
is echoed at least once; `int`,
`bool`, `float`, `double` and the three optional pairs both in a register and on the stack; the size, alignment,
field offsets and field sizes of the 36 structs and the values of the 23 enumerators are compared with C's by name.
It calls no MLX function and runs in every session. A struct or enumerator that mlx-c adds fails it until the C
tables of `src/test/framework/mlxf_abi_probe.c` list it.

The current process budget is **13**, the most the parity plan's decision 21 allows: areas `core`, `array`, `ops`,
`linalg`, `fft`, `compile`, `transforms`, `fast`, `random`, `io`, `distributed`, `kernels`, plus the `object_contracts`
guard group (37 members, including invalid FFT normalizations, dtypes
outside `MLX_DTYPES`, a Metal kernel spec without outputs, an empty kernel applied, segments of the wrong shape, a
factorisation of a rank-1 array, an unknown triangle, a convolution spec with a list of the wrong length,
float64 convolution operands or Hadamard input, a strided
view reaching past its input, `matmul` of two integer arrays, a categorical draw given `num_samples` and `shape`
together, a normal draw whose array mean does not broadcast to its shape, a gradient with respect to position 0, a
compile mode outside `MLX_COMPILE_MODES`, a causal attention given a mask, a rotary embedding given one offset for two
batches, a normalisation given an empty weight, the fused attention kernel demanded on the CPU device and a message sent to
rank 0). Error reductions in test code go through
`nan_maxval` (`src/test/framework/mlxf_test_reduce.f90`, rule `nanmax`), which turns any NaN into +infinity. The `fast` area (the parity
plan's decision 21) runs custom Metal kernels on the GPU against exact Fortran references and checks their
refusal on the CPU device; it provokes a Metal compilation failure on purpose, which is why it has a process of
its own. Its sub-suite `fast_layers` checks `mlx_layer_norm`, `mlx_rms_norm`, `mlx_rope`,
`mlx_scaled_dot_product_attention` and `mlx_cross_entropy` against real64 loops over Fortran subscripts within
`FAST_TOLERANCES` (calibrated on seed 1 on both devices, frozen, then seeds 2 and 3), on both devices. The `random` area (the parity plan's decision 21) judges every sampler by the mean and the variance of 2^20
values against its distribution's, within `RANDOM_SIGMAS` standard errors, on both devices and on keys of three seeds,
and checks keys, shapes, dtypes, categories and permutations exactly; it seeds MLX's global key, which is why it has a
process of its own. The `io` area (decision 21) writes every transfer kind at ranks 0 to 4 to `.npy` files, reads
each file as bytes (the NumPy header parsed in Fortran: the kind, the shape reversed, the data equal to the host
array's bytes), reads it back as an array and writes it again byte for byte; it checks safetensors and GGUF round
trips with names and metadata, the refusals through `status`, `nbytes`, `itemsize` and `mlx_buffer_size`, and the
text of a graph; it writes files in its working directory and deletes them, which is why it has a process of its
own. The `distributed` area (decision 21) checks the group of one process the gate gets: its size and one-based
rank, the five collectives returning their operand, and the refusals of messages, of a split and of a strict start
through `status`; MLX initialises its backends once per process, hence a process of its own. `unit_distributed
suite=distributed_ring` is named-only: two processes started on MLX's ring backend (the parity plan's Progress has
the command and the host file); the gate never runs it. `unit_core`'s sub-suite `stream` checks streams (a stream
of one's own as a device's default, waiting for it), device availability, the memory and wired limits and the
refusal of a Metal capture. The `transforms` area (decision 21) checks `mlx_value_and_grad`, `mlx_vjp` and `mlx_jvp` on a
polynomial, `exp(a x)` and a chain of two matrix products against closed-form derivatives within `GRAD_TOLERANCES`
(calibrated on seed 1 on both devices, frozen, then seeds 2 and 3), and exactly: positions among the inputs, custom
rules, a checkpoint, `mlx_stop_gradient`, `mlx_depends`, the gradient function's lifecycle and its failures through
`status`; its sub-suite `export` writes functions to files in its working directory, reads them back and deletes
them, and switches compilation off and on, which is why the area has a process of its own. The compile suite also
checks empty local handles in a two-thread OpenMP region; no live MLX work is submitted there. The operation areas compare both devices with independent Fortran
references; `array` also runs 10,000 evaluated iterations per new operation family and checks exact
active memory, live handles and stale releases. The compile area checks byte identity for exactly
representable compiled/uncompiled arithmetic on each device, shapeless trace reuse and callback error
recovery; the array area also runs 10,000 compiled calls and verifies complete closure teardown.
The kernels area holds test-only models of SIMPLE's pipelines written against `mlxf` as a user writes
(`src/test/toys/`; the toy example policy rules the form of new ones and of their refactoring); its sub-suite `polar_table` checks the polar table's scoring workspace
on a seeded fixture against a double-precision ring oracle, on both devices, with row bounds calibrated
on the CPU device and frozen in `src/test/framework/mlxf_test_defs.f90` before the first GPU run; the draw on the
device's own rows, refusals of mismatched blocks, schedule identity and the workspace's lifecycle. Its
sub-suite `polar_shiftmap` checks the workspace's shift maps on analytic fixtures against a direct
double-precision residual at every cell, with caps confirmed on the CPU device and frozen there before the
first GPU run: the maps, the mode where its margin is clear, the zero radius, the folding of orders beyond the
directions, the Nyquist ring, the width and the log evidence against the host's moments, candidate order and
tiles, refusals and rebuilds, and 100 prepare-score-invalidate cycles. The shift-map suite also checks
requested-output profiling, changed weights/grid/band, strict width cutoffs and exact teardown, an exact tie (the
mode the first cell in SIMPLE's order), and each pair's width and log evidence against the host oracle on three
keyed-noise seeds. Its sub-suite `oracle_polar` asserts the self-checks of the polar score's and the shift map's
host oracles within their own limits (host only).
Its sub-suite `polarft_tail` checks the fused tail of the dense score (a custom Metal kernel, the form `metal`):
the refusal on the CPU device, identity and repeatability, small tile plans against the compiled tail within
frozen bounds, and the kernel objects' lifecycle; `polarft_calc` and `eul_prob_tab` run their GPU checks with
both forms. Its sub-suite `oracle_projection` asserts the self-checks of the projection's host oracles (the
direct transforms' 12, the projection's 32). Its sub-suite `projector` checks the toy projector's polar gather
(the graph form on both devices, the fused Metal kernel on the GPU) on the oracle's phantom, a seeded cube and the
edge and boundary queries against the double-precision projection oracle, within `PROJ_FIXTURE_ERR` (calibrated on
seed 1 on both devices, frozen, then seeds 2 and 3), with its controls (a constant spectrum, the identity against
the oracle's own polar coordinates, a plane wave's pattern, Hermitian pairs), repeatability, 100 lifecycle cycles
and the fused form's refusals. Its sub-suite `projector_chain` takes two projected volumes through family A on both
routes (host and device) and both forms to the dense rows, against an oracle chain within `PROJ_CHAIN_ERR_HOST`
and `PROJ_CHAIN_ERR_DEVICE`, with the refusals of the device route and three runs bit for bit.
Its sub-suite `pcg_solver` checks the toy PCG engine (`mlxf_toy_pcg_solver_mlx`, its record in `mlxf_toy_pcg_solver`) on both devices: every stop, count
and reason on small diagonal systems whose iterates are known in rationals (`rtol`, `xtol` and their order, the step
test's epsilon, `maxits`, fixed iterations, indefinite products at iterations 1 and 2, the refusals, a used and a
rejected start, the recomputation's 24, 26, 31 and 52 applications), and the stencil problem of
`mlxf_oracle_pcg` through a test-only operator against its explicit matrix and Cholesky. Its sub-suite
`reconstructor_pcg` checks the toy `reconstructor_pcg` on the full-coverage fixture (n = 8, `mlxf_oracle_recon_fixture`)
against `mlxf_oracle_recon_pcg` on both devices, within `RECON_PCG_TOLERANCES` (calibrated on seed 1 on both
devices, frozen, then seeds 2 and 3): the mask, window, envelopes, kernel and preconditioner spectra, ridge and
right-hand side; the operator and the preconditioner against their explicit matrices; the iterates of SIMPLE's
production (2 and 5 iterations, absolute ridge) and of the engine's rules up to their stop; start and ship; three
assemblies bit for bit; 100 lifecycle cycles; each of the operator's five procedures on host volumes against its
device form brought to the host, byte for byte, and its refusal on the host backend. Rule T (200 iterations past the
engine's rules) is reported, not gated. The host route's accumulation of the fixture's planes is held to the oracle's
lattice fed the same planes (n = 8, 16 and 32, the gate `accumulators`), its batch walk to its per-particle loop word
for word (forced ranges on both indices, chunks, the rule's own ranges, the batch in two calls, c1 and d2, teams of 1
to 16, the batch in reverse as the control that differs), and an accumulated half to the oracle's solve at the
solve's tolerances; the MLX backend's refusal of the accumulation is checked on both devices.
`unit_kernels suite=reconstructor_pcg_n32` is named-only: the same at n = 32 against the oracle's matrix-free
products (the iterates at 1, 2 and 5 and the stop iteration and test judged, the stop iterate reported).
`unit_kernels suite=polar_shiftmap_accuracy` is named-only: a direct-residual sample at the production
window/screen geometry, on both devices. It uses the same frozen caps, has assertions, and is outside the
fast CTest process budget.
Its sub-suite `seam` checks the shape the toys share (toy example policy, section 8), on both devices: the opaque
device state's lifecycle on a test double (a scalar and an array `class(device_work)` component, a wrong dynamic
type refused), and of the calculator, the projector and the reconstructor 1,000 cycles of `new` and `kill` that
leave the live handles and the active memory as they were, the host backend making no device object, and what the
host backend cannot do refused with its message. Its sub-suite `polarft_host` checks the polar calculator's host
route (`l_mlx` false): the distances and the drawn rotations against `mlxf_oracle_polar` at the MLX backend's
tolerances, the same bytes from a team of 1 and of 4 threads, the fill's two branches within those tolerances on
seeds 1, 2 and 3, and the refusals; it writes the table as lines `polarft_host ...` in hexadecimal.
`scripts/check_toy_offstate.sh` builds `test/offstate/` (the toys' host files and glue stubs without `USE_MLX`
and without the library) in Debug and Release, runs its program and, with `--exec`, holds its table to the lines
of `unit_kernels suite=polarft_host` byte for byte; the release gate runs it, and it is not a CTest entry.
Constants several test modules share live in `src/test/framework/mlxf_test_defs.f90`, a defs module (rule `defs`).
Its sub-suite `eul_prob_tab_neigh` checks the reference lists on the polar host route's fixture: the calculator's
list route (any list, the dense route for every reference in order) against the memo oracle within bounds
calibrated on the CPU device (`POLAR_NEIGH_*`), against the dense route bit for bit on the host and the CPU device
and within the tail's tolerance on the GPU; the driver `eul_prob_tab_neigh` (cones, the two-stage state fill, both
block orders, the covers route, dense and pairs) against the oracle of the lists `mlxf_oracle_neigh` (sub-suite
`oracle_neigh`, its self-checks), exactly for the lists, pools and occupancy; repeatability over repeats, slots,
teams and invocations; and the pair-list kernel's frozen tolerance on the GPU and its refusal elsewhere.
Its sub-suites `oracle_pose` (the pose oracle's 32 self-checks asserted), `cartft_calc` and `cartft_pose_opt` check
the Cartesian calculator and its optimizer against `mlxf_oracle_pose` on seeded fixtures built through the
oracle's public interface (`mlxf_cartft_fixture`): the prediction (local and global measures), the objective,
gradient, scaled matrix and scale of both objectives, the shift terms, the clamp, a near tie, the shell residual,
the resumable solve against the oracle's steps, recovery of planted poses (starts the reference solve recovers),
noisy agreement with the oracle's solve (both solves stop at `CARTFT_LM_RELATIVE_TOL`), independence of batch and
team and repeatability, in the graph form on both devices, the fused form on the GPU and the host route; the numbers
are frozen on seed 1 over the devices, the objectives and the host route, which is held to them on seed 1
(`CARTFT_*` in `mlxf_test_defs.f90`), and judged on seeds 2 and 3 at twice, or four times where rulings R3 and R4
set it.
`unit_kernels suite=cartft_calc_n64` is named-only: the middle fixture (box 64, shells 2 to 25) and the
accumulation tables of both forms.
The polar continuous solve has three sub-suites on the host and four on the device. `oracle_polar_cont` asserts the oracle's 20 self-checks (the
frame, the sections and their tilt derivatives against differences and Friedel mates, the grid objective by three
routes, the Fourier interpolation, the gradients against differences, the identities between the three solves,
SIMPLE's matrices against the Hessian where it is exact, and the oracle's bounded solve). `polarft_cont_calc` holds
the host's sections, tilt derivatives and the shift, joint and view evaluations (objective, gradient, matrix) to the
oracle on seeded fixtures built through its public interface (`mlxf_polar_cont_fixture`), with the cache's rule, the
frame, a team of four against one thread bit for bit, and the refusals. `pftc_shsrch_grad` checks the engine with
the bounded problem fed the oracle's terms against the oracle's own solve, the recovery of planted poses against the
oracle's minimiser of the same objective (within fixed ceilings and an objective bound on every seed, the minimiser's
distance from the planted pose printed as the definition's bias), the transaction's branches bit for bit (a
solution at the disk's rim is valid and returns its seed), and
repeatability alone, in a batch of 64 and on teams of one and four. The evaluations' numbers are frozen on seed 1
(`POLAR_CONT_*`) and judged on seeds 2 and 3 at twice. `unit_kernels suite=pftc_shsrch_grad_n64` is named-only: the
middle fixture (box 64, 72 samples a half ring, shells 2 to 25).
The device route has `polarft_cont_device` and `pftc_shsrch_grad_device`, on both devices: the sections and the three
evaluations' terms of seeds 1 to 3 against the oracle (frozen on seed 1 as the largest over the GPU and the CPU
device of Apple silicon and of x86-64, whose sums MLX orders differently, and judged at four times those values on
seeds 2 and 3), recovery of planted poses against the oracle's reference solve within the host's ceilings, and bit
repeatability of a round (twice, an entry alone in a round, a round in tiles) and of a batch of 64 on teams of one and
four, against one alone; for each solve and form one round of twice its tile and three entries has each entry the bits it
has alone, whatever the tile. `polarft_cont_fused` and `pftc_shsrch_grad_fused` hold the shift evaluation's kernel and
the view's cut kernel to the same checks on the GPU, with the fallback to the graph form when the device is the CPU or the source is refused. The
continuous sub-suites together take about 4 s of the fast gate in Release. `unit_kernels suite=pftc_shsrch_grad_n64_device`
is named-only: the middle fixture's solves on the device (232 checks, about 80 s).
`oracle_gridding` asserts the gridding oracle's 13 self-checks. `reconstructor` checks the toy gridding
`reconstructor` on the oracle's three planes at n = 8, a fixture of exact ties, the stored half and the correction
on the oracle's own accumulators and the adjoint identity at n = 8; `reconstructor_n16` on 64 seeded planes at
n = 16 with weights, both halves, a twofold axis and several batches, the driver `calc_3Drec`, the adjoint, the
pull's batch splits and tile shapes, and the pull against the host route's batch inserted by slabs (a team of four,
seven slabs) word for word; `reconstructor_host` on the host route (its team; the batch entry against
the plane by plane loop byte for byte at teams of 1 to 30 threads, with the slabs and the axis its slab rule gives
near-top views, side views and batches it cannot balance, and the slab worker forced on both axes and on unequal
layouts; and the table the off-state program writes byte for byte). The graph form on both devices and the pull on
the GPU are judged by the rows
`REC_INS_TOLERANCES` of `mlxf_test_defs.f90`, frozen on seed 1 (as rulings R1 to R4 of run `mlxf_kernel_k6` set
them) and judged on seeds 2 and 3 at twice.

Its sub-suites `polarft_objfun` and `strategy3D` check the cc objective and SIMPLE's classic strategies (the best
pair, the best peaks, the hill climb) on the strategy fixture (the polar host fixture with two identical
references, a particle of zero power and noise-free copies): the host route's `gen_objfun_vals` and the MLX
backend's graph pair stage on both devices against `mlxf_oracle_polar_objfun` (gate S, the tolerances
`POLAR_CC_TOL`, `POLAR_SCORE_TOL` and their `_DEV` forms, frozen on seed 1), the strategies and the device's
reductions against the oracle's reductions of their own tables exactly (gate L, on the fixture and on handmade
tables) and of the oracle's tables (gate D, the near-tie bounds `POLAR_PEAK_NEAR`, `POLAR_SHC_NEAR` and their
`_DEV` forms), a team against one thread, a batch of other places, the two backends against each other, and the
device's repeatability (its digest lines are compared over two invocations); `strategy3D` writes the lines
`strategy3D_host ...` that `scripts/check_toy_offstate.sh` compares. Both are above 0.5 s in Release (about 0.9 s
and 1.5 s): the oracle's direct sums in double precision of every rotation of 1,760 pairs, for three seeds and two
objectives in each, which no sub-suite may share with another (no module state); together they take the Release
fast gate from 11.23 s to 13.41 s, 0.18 s above the 2.0 s their plan allowed (run `mlxf_kernel_k7`).

**Benchmarks** are `mlxf_test_exec test=bench_<x> suite=<mode> [key=value ...]`, listed in the registry's
`BENCHES` table and reached through `run_bench` (`check_test_registry.py` holds the two to each other). They
run by hand, never in CTest, and append rows to `./bench_<x>*.tsv` in the working directory. A mode that
measures asserts nothing. A mode that judges, such as `bench_polar_table suite=accuracy` (the polar table's
64,000-pair block against its DFT-matrix oracle, at SIMPLE's sizes), uses the assertions of `mlxf_test_utils`
and fails the process like a test. Its bounds are calibrated on the CPU device and frozen in
`src/test/framework/mlxf_test_defs.f90` before its first GPU run. `bench_polar_table suite=shiftmap` measures the shift
maps on SIMPLE's grid (read from a key = value file of SIMPLE's rows) with SIMPLE's column names.
`bench_projector` times the reprojection of one state at SIMPLE's bench (`suite=time`: the canonical driver to the
evaluated banks; `suite=chain`: on to the reference bins on `route=host|device` and a dense score) and judges 16
directions against the oracle on the device's own transform (`suite=accuracy`, `PROJ_BENCH_ERR`); unlike the polar
bench, a key a suite does not read stops it. `bench_recon_pcg` runs the toy `reconstructor_pcg` at SIMPLE's boxes (n = 160 and 256, the padded 320³ and 512³):
`suite=transform` the padded transforms alone; `suite=time` the canonical driver (new, the support, `set_raw_accum`,
`end_accum`, the solve, kill) per `system=P|R` and `rules=F2,F5,E,R4`, with `out=` for the maps' bytes and the
histories in hexadecimal for comparing two invocations; `suite=profile` the stages and pieces; `suite=probe` the
transforms' share, the cost of a wait, the inner products' forms and the drift; `suite=accuracy` the device against
the oracle at bench size (it asserts). A key a suite does not read stops it.
`bench_insert_probe suite=probe` measures an atomic gridding insertion
against the gridding oracle (the protected-update probe of the roadmap's decision 14). `bench_blas
suite=crossover [nmax=]` times `sgemm` and `cgemm` through the system's CBLAS (Accelerate, linked to the test
executable on macOS only) against `matmul` on MLX's CPU and GPU devices, with and without the transfer from and
to Fortran arrays, and prints the first size at which MLX wins (`doc/how2s/how2replace_blas.md`). `scripts/run_parts.sh`
starts any of them (its arguments `test=`, `suite=`, `unit=`).
`tail=graph` or `tail=metal` selects the tail's form in `accuracy`, `time` and `profile`; `suite=time` reads
`passes=` (default 3) and writes the passes and their median; `scripts/run_parts.sh` sums its parts' median
rates. Timed runs follow the plan's sampling rules: Release, best of 3 after a warm-up, two invocations, and
the precision mode in every row. Launchers start immediately and record load; the user is responsible for
the machine's state. They neither wait for low load nor refuse or discard runs because another build or test
process exists. `suite=shiftmap` refuses `nthr=`: the maps run on the
device with one submitting thread. A key a suite does not read stops the benchmark (exit status 2), as in the
other benchmarks. `suite=neigh` times the neighbourhood fill of one part (`lists=route|dense|pairs`: the list
route, the dense fill with selection, the pair-list kernel; comma lists of `bt rt mode cone order orient`;
`seed=`), appending the list's columns (listed and computed pairs, occupancy, blocks, the pools, the host step)
to the 30 that `scripts/run_parts.sh` reads; `check=1` holds the list route on the accuracy block to its frozen
bounds (`POLAR_NEIGH_BLOCK_*`). `suite=maps` times one map's maps (`maps=window|screen`, one `ptiles=`) of one part
(`nparts=`, `part=`, `go=`) with `passes=` timed passes and writes one row of `bench_polar_table.tsv` in the time
suite's column order, so that `scripts/run_parts.sh` (`suite=maps unit=maps`) times the maps at
one or more processes; `nthr=` sizes the host team only. `suite=classic` times the classic strategies of one part
on the MLX backend (`objfun=cc|euclid`, `reduce=greedy|peaks|shc`, `npeaks=`, the graph forms `tail=graph`,
`form=graph`): a warm-up search, then `passes=` searches by `strategy3D_batch`, one row in the time suite's columns
and a digest line of the orientations found (`run_parts.sh`'s `suite=classic`). `widths=quarter|none` selects synthetic
cutoff survivors; `widths=all evidence=0` is the matched baseline. Cutoff/evidence rows do not claim an
all-width CPU speedup. Grid files must carry fresh `simple_commit`, `fftw_plans` and full-team rates before
ratios are used; `revision=` identifies the measured mlx-fortran tree. Performance runs are currently deferred
by the owner; running either accuracy suite is correctness validation, not a throughput benchmark.

`bench_kernel_forms` sets ways of writing a Metal kernel beside the toys' current kernels, on the GPU only (a
session without one is refused). The current kernels enter through the toys' own spec functions (`tail_spec`,
`gather_spec`, `probe_spec`), so the bench holds no copy of a current source; the alternatives' sources and specs
are in `mlxf_bench_kernel_forms_src.f90`. `suite=probe [form=a|b|c|d]` asserts what threadgroup memory and the
SIMD-group functions give through the wrapper. `suite=tail|reduce|sizes|select|insert|waits` take `mode=agree`,
which asserts each alternative against the current form before anything is timed (bit for bit where the order of
the arithmetic is the same, else within `FORMS_REDUCE_TOL` or `FORMS_INSERT_TOL`, frozen in
`mlxf_test_defs.f90` on seed 1), and `mode=time`, which runs an A-A control and five interleaved pairs of medians
of five and prints decision 3's verdict of the kernel-forms plan; `suite=tail mode=part` is one process of
`scripts/run_parts.sh` (`test=bench_kernel_forms suite=tail`) and `suite=sizes mode=compile`
the first evaluations of new sizes in a fresh process. A key a suite does not read stops it.

`bench_workflow` runs a toy's workflow in a part's share as SIMPLE runs it, on the toy's CPU route (`mode=cpu`:
plain Fortran under OpenMP, FFTW in single precision where the route transforms, no MLX array, so its record's MLX
peak is 0 or the record is refused) or with the GPU (`mode=gpu`, the forms the kernel runs kept, set explicitly):
`suite=<workflow>` (`null`, `insert`, `match`, `reproject`, `pose`, `pcg`, `shift`, `joint`, `view`, `hybrid`), `size=bench|small` (the sizes are named constants of
`mlxf_test_defs.f90`; `match` has twelve 2D sizes besides, `88l100` to `128h500`), `nparts=`, `part=`, `nthr=`,
`go=`, `passes=` (default 9), and for `match` at a 2D size `form=dense|prefix|pairs|greedy|shc` with `keep=`
(1 to 100, the percent of the bank a particle keeps, required by `prefix` and `pairs` and refused by the others;
a form other than `dense` at a 3D size, or either key for another workflow, is refused). A part makes its data, runs a warm
pass, waits for the go file, runs the timed passes, then one profile pass in which each stage ends evaluated, and
appends its record to `BENCH/WORKFLOW_<NAME>_<MODE>_BENCH_PART<p>.txt` (`mlxf_test_bench_io`, SIMPLE's report
layout) and its row to `bench_workflow.tsv` (the columns `scripts/run_parts.sh` reads). `mode=agree` asserts the two
routes' outputs against each other at one part (bit for bit where the kernel run proved identity, else within the
sum of the two routes' frozen bounds); for `match`'s forms it adds each form's own checks (the kept sets and lists
against an independent count, the invalid kind of a masked entry, the listed entries against the dense rows, the
reductions' choices under the near-tie rule). `scripts/run_workflow.sh <workflow|all>` runs the protocol: the same
`nparts` x `nthr` for both modes (default 3 x 10), two invocations per mode interleaved CPU, GPU, CPU, GPU, and
`scripts/workflow_summary.py`'s table of the stages' CPU and GPU seconds, their ratio and the flags of a weak
baseline (weak scaling, a slow cost per thread). The table gives each mode's spread and marks one beyond the
spread frozen on the base (2.3 %); the driver runs no further invocation for it. A repeat is the user's call: a
second run into the same `out` adds its invocations to the table. The parts of `insert`, `match` and `pose` split the work or each take a share of their own; every part of
`reproject` prepares the whole state, as every process of a job prepares its references; `pcg`, one step of a job,
runs as one process with all the threads of the setting (`nparts=3 nthr=10` is run and recorded as 1 x 30), or
with `one_nthr=` threads on a host whose threads beyond a number slow it down. Each mode has its own series table
(`series/<workflow>_<size>_<mode>.tsv`, with `form=` `<workflow>_<size>_<form>[<keep>]_<mode>.tsv`, and a record's
`form` line puts the form into the summary's setting) and, before its first split, its own seed: one untimed invocation at one
part, from which the memory guard of `scripts/run_parts.sh` predicts the split (the host's memory, and on a CUDA
host the card's, where a CPU pass holds nothing and a GPU split is predicted from a GPU pass). A record's
`logical cores` is what OpenMP counts, hyperthreads included. Times
never pass or fail; the CPU pass is the toy's route and is never called SIMPLE's. Built without FFTW, the CPU pass
of `match`, `reproject`, `pose` and `pcg` is refused with the install's name (`mode=gpu` runs). `mode=agree` of `pcg` ends
with the runtime's note that `IEEE_UNDERFLOW_FLAG` is signalling; its assertions are what pass or fail. A key a
mode does not read stops it.

`pcg`, `reproject`, `pose` and `hybrid` transform a padded cube on the CPU route and take `plan=estimate|measure`
(default `estimate`, the one algorithm in every process, which the identity tests and the agreement modes use;
`measure` plans the cube by FFTW's measurement before the passes, its seconds recorded apart as `FFTW planning`);
the other workflows refuse the key. `scripts/run_workflow.sh` passes `plan=measure` to them unless told
`plan=estimate`, and the plan is in every record, in the names of the series and runs, and in the summary's
setting.

`suite=hybrid` is the connected chain (`mlxf_toy_hybrid_cycle`) on its fixture (`mlxf_oracle_hybrid_fixture`: one
image a particle, its Cartesian and polar forms from it): two iterations a pass, each of reference preparation,
matching, pose, insertion and the PCG, the second on the first's maps, the pass starting from the fixture's maps.
Its modes are `cpu` (the host routes throughout), `hybrid` (the GPU's reference preparation, matching, pose and PCG
with the host's insertion, the accumulators handed packed to the device) and `agree` (each route's chain against
its plain composition, the per-particle loop and a particle a slot, word for word; the routes' agreement with each
other is reported); `mode=gpu` is refused. Its keys: `pcg_iters=2|5` (default 2), `insert=cpu` (`gpu` is refused:
no pull exists for the padded lattice), `phase=chain|parts`: the chain is one process with all the threads (as
`pcg`), and `phase=parts` runs the parts' phase, a part's share of the particles through one iteration's first four
stages, no PCG. Its record names each stage's route as it ran, the fixture, the iterations' seconds of the last
pass and the digests of the assignments, poses and maps; a stage's refusal (a calculator's, a form other than the
one asked) refuses the record and the exit status. The chain's checks are sub-suites of `unit_kernels`:
`hybrid_cycle` (the fixture, the tiny chain on each route with every handoff checked by its edge, the handoff of
the packed accumulators, the refusals) and, named-only, `hybrid_cycle_checks` (the polar forms at box 32, the planes
from posed particles and the map's scale at boxes 32 and 64, the insertion's forms at the chain's teams) and
`reconstructor_pcg_teams`.

`bench_reconstructor` is the gridding insertion at box 160 (1,000 planes in batches of 500): `suite=probe` the design
probes (`item=scatter|coords|inputs|walk|argsort`), `suite=accuracy` rows T3 and T4 against the reference on the
form's own coordinates (`seed=`), `suite=repeat` three insertions with their digests, the batch splits and the tile
shapes, `suite=driver` one half of `calc_3Drec` with its splits and kernel counts, and the driver for
`scripts/run_parts.sh` (`test=bench_reconstructor suite=driver unit=copies`;
`form=graph|pull|null`, `device=`, `tile=`). A key a suite does not read stops it.

`bench_cartft` is one part's share of a pass of continuous refinement at box 160 (shells 2 to 62): per batch of
50 nthr particles the slots staged by the team and the lockstep to every status. `suite=time` is the canonical
driver for `scripts/run_parts.sh` (`test=bench_cartft unit=evals`; `form=graph|fused`,
`tile=`, `blocks=`, `tg=`, `quantum=`, `plain=`), `suite=sweep` times one batch per graph tile and partials count or
per fused threadgroup and quantum, `suite=stages` splits a pass, `suite=accuracy` holds the calculator to the oracle
at box 160 (`CARTFT_BENCH_*`); the rows add SIMPLE's units (transactions per second, passes per solve, ns per
pixel-evaluation). A key a suite does not read stops it.

`bench_polar_solve` times the polar continuous solve's host route at its bench fixture (box 160, 182 samples a half
ring, shells 2 to 62, 1,000 references). `suite=time` runs `nsolve=` solves of `solve=shift|joint|view` in one batch
on a team of `nthr=` and prints the solves a second, the evaluations a solve and the sections a solve;
`suite=stages` times on one thread (`reps=`) each evaluation with and without its matrix, the cut and the transforms
of a view evaluation, and prints the break-even ratios and the shares of a view evaluation. A key a suite does not
read stops it. The device route is asked with `route=device` and `device=gpu|cpu` for `suite=stages` and `suite=time`, and the form of
the shift and view solves' device stage with `form=graph|fused` (`suite=time`, `stages` and `sweep`; the tile printed
is the form's, and `time` and `stages` print the padding, the entries evaluated over the entries asked);
`suite=sweep` times rounds of 1 to 2,048 entries (the tile's choice and the cost of an entry), `suite=inframe` compares SIMPLE's
interpolated objective with the in-frame model's on the oracle (the minimisers and the objectives' differences),
and `suite=terms` holds the evaluations at the bench fixture to the oracle. `suite=stages route=device` prints a round's
shares (the transforms, the copy, the cut), the break-even ratios of the device and each stage's ceiling for a fused form.

The three polar solves are also workflows of `bench_workflow`: `suite=shift|joint|view`, with the sizes `small` and
`bench` (the counts are named constants of `mlxf_test_defs.f90`), one type serving the three. A particle gives ten shift
solves at the grid rotations about its planted one, its joint solve, or three view solves on three references, each from a start
0.6 pixel off the planted shift; the CPU route is the host backend with the team, one solve a thread, and the GPU route
the lockstep rounds. `form=graph|fused` selects the shift solve's form (the others are refused a fused form). `mode=agree`
judges the solves that have a planted pose (the planted rotation's candidate of the shift, the particle's own reference of the view) within the sum of the
two routes' recovery bounds, and prints the others.

### CUDA exception 40

Affected MLX: 0.32.4.
Upstream fix: 0.32.5, [PR 4568](https://github.com/ml-explore/mlx/pull/4568), source-confirmed.
Local status: pending validation.

The `fast` assertion `a negative integer parameter compiles` fails on the pinned CUDA build because
negative template arguments enter an invalid kernel name. Retain `CUDA_EXPECTED` until the assertion
passes on Blackwell against the upgraded dependency; then remove both the expected-failure row and
`XFAIL_LEDGER` entry together. No CUDA pass against 0.32.5 has been observed. The number is the historical
upstream question ID; this policy owns its lifecycle, independently of the Apple questions document.

## 2. What a test is

- It can fail, and its failure reaches the exit status (`mlxf_test_utils` assertions; `mlxf_test_exec`
  exits 1 when one failed).
- Its expected value comes from outside the code under test: a closed form, a brute force in plain
  Fortran (double precision where it matters), an exact array operation, or numbers from an emulation
  pasted with a note on how they were made.
- Its tolerances are named and derived from the arithmetic, or measured on the CPU device and frozen
  before the test is used as a gate. A tolerance widened until a test passed is a finding.
- It asserts conventions: memory order, index base, dimension numbering, FFT sign and normalisation.
- Storage identity is compared with `bits_equal` (transfer-based), never `==` on reals.
- An error is reduced with `nan_maxval` or `nan_max` (`src/test/framework/mlxf_test_reduce.f90`, rule `nanmax`), never
  `maxval(abs(...))` or `x = max(x, abs(...))`, which may skip a NaN; a history is finite before it is compared.
- Two samples of the active memory are compared only after `mlx_synchronize()`: the device releases a buffer
  when the work that used it completes, so a sample taken while the stream is busy counts buffers in flight.
- Its random draws come from fixed seeds.
- Four kinds, never mixed: identity (bytes equal), correctness (against an independent value),
  robustness (a distribution over seeds), performance (timings, never pass/fail).
- A test that comes with a fix is shown to fail on the tree before the fix.

## 3. Failure paths

- A stop that is the library's contract (a stale handle used, an operation on an empty array, a call from
  inside an OpenMP region) is tested by a member of a guard group, run by
  `mlxf_test_exec expect_aborts <group>` in its own child process and accepted only when it exits with
  `MLXF_HARD_ERROR_STATUS`; the parent reports every faulty member. Never a raw `WILL_FAIL`: it accepts
  any non-zero exit, a broken fixture or a runtime check included. One guard group is one CTest entry.
- The intended stop is the last statement the child can reach, and its fixture is proven by a passing
  sibling. Errors a checked procedure reports through `status` are tested in-process.
- A member is a row of the `GUARDS` table and a `case` of `run_guard` in `src/test/framework/mlxf_test_registry.f90`;
  the child is `mlxf_test_exec guard=<member>`, and `mlxf_test_exec expect_abort <member>` runs one member as
  the group does. The group `object_contracts` holds the stops of the binding contract (an operation on an
  empty array, a stale handle used, a call inside an OpenMP region, a float64 operation built on the GPU, and
  the one-thread guard on the paths that touch no operand: an empty evaluation list, `mlx_live_count`,
  `mlx_last_error`, a live private copy released in a region).
  Without a GPU the members are not run (each would stop for that reason instead of its own): a skip, or a
  failure under `MLXF_REQUIRE_GPU`.
- No test pins a compiler defect: a compiler that fixes one must not fail the build. A test that meets a
  defect accepts the conforming result as well (the allocatable handle component: a counted copy or the
  diagnosed bitwise one) and tests the diagnosis through a bypass every compiler takes (`allocate(source=)`).

## 4. Devices

- MLX runs an operation on the CPU device or the GPU device (Metal or CUDA). A test of an operation runs on
  every device present; `mlxf_test_exec device=cpu|gpu|all` (default `all`) restricts it. A tester takes
  its devices from `test_devices(devs)` of `mlxf_test_utils`.
- The sessions, one classification (`mlxf_test_utils`: `test_devices`, `gpu_present`, `cpu_only_mlx`,
  `gpu_check_runs`, `metal_check_runs`; the guard gate of `mlxf_test_exec` and the outside programs of
  `test/consumer/` follow it). The GPU backend is what `mlx_metal_is_available()` and `mlx_cuda_is_available()`
  report (at most one is true):

  | GPU backend | GPU count | session | tests | under `MLXF_REQUIRE_GPU` |
  | --- | --- | --- | --- | --- |
  | Metal | > 0 | Metal with a device | the devices `device=` asks for | as they are |
  | Metal | 0 | Metal without a device (headless, sandboxed, virtual) | skip: `SKIP: no GPU device in this session; a Metal build of MLX cannot allocate` | failure |
  | CUDA | > 0 | CUDA with a GPU (`scripts/build_mlx_deps.sh --cuda`; the count is `cudaGetDeviceCount`'s, `CUDA_VISIBLE_DEVICES` applies) | the devices `device=` asks for; a check of Metal's own behaviour skips with `SKIP: Metal-only check on a CUDA build` | as they are |
  | CUDA | 0 | CUDA without a GPU (none present, or none visible through `CUDA_VISIBLE_DEVICES`) | skip: `SKIP: no GPU device in this session; a CUDA build of MLX cannot allocate` | failure |
  | none | 0 | CPU-only MLX (`scripts/build_mlx_deps.sh --cpu-only`; on Linux every build but `--cuda`) | the CPU device; a check that needs the GPU or Metal's allocator skips with `SKIP: GPU-only check on a CPU-only MLX build` | failure |

  A GPU is present when `mlx_device_count(MLX_DEVICES%gpu) > 0`; the two backend queries say only what was
  compiled in. A Metal or CUDA build of MLX without a GPU cannot allocate arrays on either device (CUDA's
  allocator needs a GPU at its construction), the memory limits included; a CPU-only MLX allocates on the heap.
  Without NVIDIA's driver library a CUDA build does not load at all (its `libmlx.so` needs `libcuda.so.1`): a
  build host such as dell2 links through the toolkit's stub (`MLXF_CUDA_STUB_DIR`) and runs nothing. Nothing of
  the CUDA sessions has run yet; they run at work (the CUDA plan's Part C). A test asserts no more
  about an absent device than that the call returns: MLX 0.32 accepts an absent GPU as the default device and
  fails only at the first allocation. Test code asks for the GPU only through `mlxf_test_utils` (rule
  `devquery`; the device tester, which tests the count itself, is its ledger). Each `GUARDS` member names the
  device its fixture needs (`cpu` or `gpu`); on a CPU-only MLX the `gpu` members skip with the same message. The
  GPU-only checks of the fast gate on a CPU-only MLX, five: in `unit_core` the GPU's device information, the
  recovery gate (the maximum buffer is the Metal allocator's), the memory and wired limits (Metal's allocator) and
  a Metal capture, and `guard_float64_on_gpu`; the Metal kernels' GPU tests run only on the GPU anyway. The
  Metal-only checks (`metal_check_runs`) are the recovery gate, the memory and wired limits, the Metal capture,
  the failed evaluation beyond the maximum buffer of `unit_io`, the device tester's `max_buffer_length` and
  `memory_size` keys (a CUDA GPU checks its `total_memory`, `free_memory` and `sm_XY` architecture instead), and
  the kernel wrapper's threadgroup above the device's limit (CUDA clips the block to the grid): with
  a GPU they run on Metal and skip by name on CUDA, without one they skip as the GPU-only checks do, and a
  session's counts stay those of its backend. A toy's fused form (a kept custom kernel: the polar tail, the
  pair-list kernel, the projector's gather, the pose evaluation, the reconstructor's pull) is picked by its
  testers only where MLX builds its kernel (the kernel has the source of MLX's backend); elsewhere they skip it with
  `SKIP: MLX refuses the fused form's kernel here: <the kernel>`. A kernel MLX refuses is a fallback, never a stop:
  the toy prints the refusal and runs the graph form, and one GPU test per kernel shows it with the kernel's spec
  forced to refuse (a spec without a source of either backend). The
  headless gate is reproduced on a Mac with `sandbox-exec -p "(version 1)(allow default)(deny iokit-open)"` around a
  build configured with `-DMLXF_REQUIRE_GPU=OFF`; the CPU-only gate with `scripts/ci_cpu_job.sh`, and on Linux with
  `scripts/ci_linux_job.sh` (the same job, then the embedding and off-state checks).
- CMake option `MLXF_REQUIRE_GPU` (default ON on macOS arm64 and with a CUDA build of MLX, whose `libmlx.so`
  links NVIDIA's `libcuda.so.1`; OFF in the CI), a compile definition of the test executable, turns those skips
  into failures, so a development Mac or a CUDA machine can never pass the gate without running the device tests.
- GPU results are compared with tolerances, never bytes: the GPU computes in float32 and complex64 only,
  and atomic reductions sum in an order that changes from run to run. Identity tests (bytes) are for
  pure data movement; float64 is tested on the CPU device only.

## 5. Where a test goes

- In the area of the code it tests, as a sub-suite (a `run_suite` row of
  `src/test/framework/mlxf_test_registry.f90`). A new area is a row in `AREAS`, a `case` branch, an entry of
  `MLXF_TEST_AREAS` in `test/CMakeLists.txt` and a budget raise, kept in step by
  `scripts/check_test_registry.py`.
- Fast tier only if it is hermetic (no network, no user file, no dependence on core count, load or
  clock), runs in-process on one thread, and leaves no files behind. An entry above 0.5 s in Release says
  why in its registration comment. A test that is too slow for the fast label is shrunk or optimized (a
  smaller fixture, fewer iterations, a cheaper form of the same check), as long as it can still fail on the
  guarantee it names.
- **Named-only sub-suites** (owner ruling, 2026-11-22): where a gate is shrunk, a full form whose cost grows
  with the machine (the recovery gate's half-batch evaluation allocates half the GPU's maximum buffer) may be
  kept as a sub-suite listed in the registry's `NAMED_ONLY` table. Its area runs it only when `suite=` names
  it, and `test=list` lists it. The fast gate keeps a form that tests the same guarantee at a fixed cost. A
  plan names the points where the named-only form runs (a new machine, a phase exit);
  `check_test_registry.py` holds every `NAMED_ONLY` name to a `run_suite` row. Today: `unit_core
  suite=recovery_half` (and the toys' larger fixtures, e.g. `unit_kernels suite=cartft_calc_n64`). `unit_fast suite=kernel_sources` is named-only for another reason: every kernel of the
  wrapper's tests and every kept kernel of the toys carries a CUDA source, and a spec without its backend's source
  is refused through `status`;
  with `records=<dir>` it writes one record per kernel application for `scripts/check_cuda_sources.sh`, which
  wraps each CUDA source as MLX does and compiles it with NVRTC for `sm_100a` and `sm_120a` on a machine without a
  GPU (compiled, not run). Its checks stay out of the fast gate so that the gate's counts are those of the base.
  A kernel's two sources round alike: where the Metal source turns contraction off (`#pragma clang fp
  contract(off)`), the CUDA source writes every multiply that feeds an add or a subtract as `__fmul_rn(a, b)`,
  because NVRTC fuses a plain one into the add and MLX passes no option against it (rule `kcontract` of
  `scripts/check_rules.py`, which reads the CUDA source statement by statement).
- Both build types: a change to tests is verified in Debug and Release.

## 6. Testers

- `mlxf_<thing>_tester.f90` beside the module it tests: a `private` module exporting only
  `run_all_<thing>_tests`, which prints `**** running all <thing> tests ****`; each `test_<what>` prints
  its name first. A tester that owns a named-only sub-suite (section 5) also exports that sub-suite's
  `run_all_<name>_tests`. No `stop` or `error stop` in a tester outside a guard-group member.
- A tester that needs private entities is a submodule of the module it tests; no entity is public only
  for a tester. A submodule calls no private procedure whose body is in its module: no plain one (gfortran
  before 16 does not link it) and no separate module procedure either (gfortran 15 on Linux does not link that);
  a separate module procedure the module and its submodule share has its body in the submodule
  (`scripts/check_submodule_linkage.py`).
- Deleting a test needs a kept test that reaches the same branch with the same assertion.

## 7. Python

Python the build or the gate runs uses the standard library and nothing newer than 3.7, the floor of
`find_package(Python3 3.7 ...)` in `cmake/Dependencies.cmake`. Passing on macOS does not show a breach.
