# Toy example policy

How test-only code that stands for SIMPLE code is written. A toy works out a GPU kernel on a small example,
and it shows how that kernel would sit in SIMPLE's architecture. To do the second, it must look like SIMPLE:
the same classes, the same method names and call order, the same data conventions and the same layering.

Ruled by Hans on 2026-11-24 ("make the toy code that is supposed to emulate SIMPLE look a whole lot more
like it looks in SIMPLE ... make it a policy for any new toy examples that come in"). He accepted the three
points of section 7 the same day.

## 1. Scope

- **A toy** is test-only code under `src/test/` that stands for a piece of SIMPLE: a calculator class, a
  strategy's loop, a reconstruction step. It imports the public `mlxf` module, as a user does.
- **The library is not touched by this policy.** No SIMPLE type, constant or naming enters `src/core/` or
  `src/defs/`. The library offers general operations; only the toys speak SIMPLE's language.
- **The oracle is not a toy.** A toy's reference stays plain Fortran in double precision, which follows
  the mathematics and shares no code with the toy (test environment policy).

## 2. The mirror rule

1. **One toy type per SIMPLE class, under SIMPLE's type name.** The module is `mlxf_toy_<stem>`, where
   SIMPLE's module is `simple_<stem>`. Submodules follow SIMPLE's split by concern, for the concerns the toy
   has.

   | SIMPLE | Toy |
   | --- | --- |
   | `simple_polarft_calc`, type `polarft_calc` | `mlxf_toy_polarft_calc`, type `polarft_calc` |
   | its submodules `simple_polarft_memo`, `_block`, `_shiftmap` | `mlxf_toy_polarft_memo`, `_block`, `_shiftmap` |

2. **Procedures carry SIMPLE's names and are called in SIMPLE's order.** For the polar calculator: `new`,
   `set_ref_pft`, `set_ptcl_pft`, `memoize_refs`, `memoize_ptcls`, `score_block_posterior`,
   `setup_shiftmaps`, `gen_shiftmap`, `shiftmap_mode`, `kill`. A procedure with no counterpart in SIMPLE (the
   submission and collection of a GPU batch, a tile plan) is named for what it does and recorded as an
   addition (section 4).
3. **Dummy arguments are SIMPLE's:** the same names, meaning, units, kinds and order, for the dummies the
   toy keeps. Where SIMPLE passes its `parameters` or `builder` objects, the toy passes a small record whose
   members carry SIMPLE's member names, for the members it reads.
4. **Host data has SIMPLE's shapes and index meaning.** For example:
   - references are `(pftsz, kfromto(1):kfromto(2), nrefs)`, with the half chosen by `iseven`;
   - particles are addressed through `pinds`;
   - shifts are in pixels of the box the shift matrices act on, and rotations are indices of the angular
     grid.

   Device arrays may take any layout. The conversion is written where SIMPLE would write it, in the
   memoisation.
5. **The layering is SIMPLE's: strategy, then domain object.**
   - The calculator owns the references, the particle batch's memos and the GPU workspace.
   - A driver stands for the strategy's loop (the table fill with its seed, score, screen and refinement
     steps; the reconstruction's batch loop). It calls the calculator as SIMPLE's strategy calls its own.
   - Testers and benchmarks call the driver or the calculator, never the workspace's internals.
6. **The seam is visible.** All MLX state of a toy class sits in one component, a workspace type created in
   `new` and released in `kill`. Each mirrored method is either host code, as in SIMPLE, or a call into the
   workspace. The seam shows what integration needs to know:
   - which class owns the GPU state, and for how long (one part process, one iteration);
   - what is resident on the GPU;
   - what crosses to the host, and where the host waits.
7. **The execution model is SIMPLE's.** One process is one part with a team of OpenMP threads. MLX is called
   by one submitting thread from outside any parallel region (binding contract policy). Particles come in
   batches, as SIMPLE batches them.

## 3. What stays different, and is declared

- **Size.** Fixtures are small. A toy has no project file, no command line and no image I/O.
- **Trimmed members.** A toy carries the members and procedures its kernel needs, not the whole class.
- **The GPU route's arithmetic and layout,** which are the point of the toy.
- **mlx-fortran's house rules win over SIMPLE's form** where the two conflict: the layout and use-block
  rules, the comment rules, no `block` or `goto`, visibility, zero warnings. The one exception is the arity
  of mirrored procedures (section 7).
- **Every difference is written down.** A toy's design note has a section "Differences from SIMPLE": each
  member, procedure or argument that is trimmed, added or changed, with the reason.

## 4. The mirror ledger and its check

- `scripts/toy_mirror.txt` holds one line per public type, per type-bound procedure and per public module
  procedure of every `mlxf_toy_*` module (SIMPLE's `vol_pad2ref_pfts_opt` and `fproject_polar_batch_opt` are
  module procedures, so their toys are too): the toy's module and name, then SIMPLE's module and name, or
  `addition` with a reason. A tester's entries (`mlxf_toy_*_tester`) are the registry's and need no line. Its
  header records the SIMPLE commit that was read. Code comments never carry a commit.
- Rule `mirror` of `scripts/check_rules.py` fails when:
  - a public type, type-bound procedure or public module procedure of a `mlxf_toy_*` module is missing from the
    ledger;
  - a line names a SIMPLE counterpart but the toy's name differs from it, or its module is not
    `mlxf_toy_<stem>` beside `simple_<stem>` (`mlxf_toy_<stem>_mlx` stands beside `simple_<stem>` too when the
    seam ledger classes that module as device, and only then: section 8);
  - an `addition` line has no reason.
- The rule and the ledger enter with the first refactoring under this policy, in the same change, with a
  planted violation shown to fail.

## 5. Bringing a toy in

1. Its design note names the SIMPLE classes it mirrors, the methods kept, the seam and the differences
   ([`mlxf_kernel_families.md`](../implementation_notes/completed/mlxf_kernel_families.md) for the kernel
   families).
2. Its plan follows `doc/how2s/how2write_agent_plans.md` and pins the SIMPLE commit it reads.
3. The ledger gains the toy's lines in the change that adds the code.
4. SIMPLE is read, never edited, and no SIMPLE source file is copied in. A toy re-implements the miniature.

## 6. Existing code

Milestone 1's kernels predated this policy: they modelled a GPU workspace beside SIMPLE's calculator, under
their own names (`polar_table`, `score`, `prepare_maps`, `score_maps`). The roadmap's rank 0b refactored them
(run `mlxf_toy_arch`, 2026-11-24): the polar toy is now `polarft_calc` (`src/test/toys/polar/mlxf_toy_polarft_calc.f90`
with its submodules `_core`, `_memo`, `_block`, `_shiftmap`), its GPU workspace `polarft_workspace`
(`mlxf_toy_polarft_workspace.f90` and its submodules) and the driver `eul_prob_tab`
(`mlxf_toy_eul_prob_tab.f90`). No code is exempt any more: the ledger `scripts/toy_mirror.txt` lists every
public type and binding of the three modules, and rule `mirror` holds it to the code. The toy's differences
from SIMPLE are in [`mlxf_kernel_families.md`](../implementation_notes/completed/mlxf_kernel_families.md),
section 3. The projector of family B1 (run `mlxf_kernel_k2`, 2026-11-25: `mlxf_toy_projector` with its workspace
and `mlxf_toy_projector_pft_batch`) was written under the policy from the start; its two mirrored module
procedures (`fproject_polar_batch_opt`, `vol_pad2ref_pfts_opt`) brought public procedures into the ledger
(section 4), and its differences are in the same note's section 4.

## 7. Names, arity and drivers (Hans, 2026-11-24: "Accept all three")

- **The module prefix `mlxf_toy_`.** The test area keeps its name, `unit_kernels`, so the CTest entries do
  not move.
- **An arity exemption for mirrored procedures.** The house rule allows at most five dummy arguments.
  SIMPLE's signatures sometimes carry more (`score_block_posterior` has nine). A procedure the ledger lists
  as mirrored keeps SIMPLE's dummy list, as a `bind(c)` procedure keeps C's. Additions obey the rule. Rule
  `arity` reads the ledger for the exemption; that change enters with rule `mirror` (section 4).
- **A driver per strategy, under the strategy's name** (`eul_prob_tab` with `fill_tab_range` for the dense
  table; `eul_prob_tab_neigh`, which extends it as SIMPLE's does, for the neighbourhood fill; `cartft_pose_opt`
  with `refine_pose` and its lockstep `refine_pose_batch` for continuous refinement; `pftc_shsrch_grad` with SIMPLE's
  shift, joint and view searches under `lm` and its batch entries `minimize_batch` and `minimize_joint_batch` for the
  polar continuous refinement, on the sections `polarft_cont_calc` cuts; SIMPLE's classic strategies
  `strategy3D_greedy` and `strategy3D_shc` with their search object `strategy3D_srch` and `extract_peak_ori(s)`
  for the best pair, the best peaks and the hill climb, run per particle by `strategy3D_batch`, an addition standing
  for `refine3D_exec`'s loop), trimmed like the calculators. An extension in another module reads its parent's components, so a driver that is extended
  keeps them public and its callers use the bindings.
- **The connected chain's driver, `hybrid_cycle`** (`src/test/toys/mlxf_toy_hybrid_cycle.f90`). It mirrors no
  class: SIMPLE runs an iteration of refinement as `refine3D`'s loop across distributed parts, each preparing its
  references, matching and refining its particles and writing its raw accumulators, and a master that sums them
  and solves the PCG. The driver is that iteration in one process, on the toys' classes and their existing
  procedures (`vol_pad2ref_pfts_opt` with `memoize_refs`; `eul_prob_tab`'s dense fill; `cartft_pose_opt`'s
  lockstep batch; `reconstructor_pcg`'s `accumulate_batch`, `end_accum` and `solve_accum`), every binding an
  addition in the ledger. Its own are the handoffs: the pose's start from the matching's reference and in-plane
  rotation (blockdiag(M^T, 1) R_ref), the planes CTF X and CTF**2 of the refined pose with its shift removed, the
  open accumulators packed as the PCG takes summed ones (`pack_raw_accum`, the layout SIMPLE's parts write for the
  master), and the record of what each stage handed over (`hybrid_poses`) and of the route it took. It is host
  code with no device state and no switch of its own: its calculators take the MLX backend where its setting asks
  for the GPU, and the insertion is the PCG toy's host accumulation on both routes. Its fixture is an oracle's
  (`mlxf_oracle_hybrid_fixture`), handed to it as a record, so the driver compiles in the off-state build.

## 8. The integration shape (Hans, 2026-11-25: "implement the toy examples in mlx-fortran in the same way so that we can model safely over here and make the integration easier downstream")

A toy class has the file layout SIMPLE's class will have once it can run on MLX, so that the integration is a
transcription. SIMPLE's precedent is its block kernel and `USE_OPENMP_OFFLOAD` (read at `d354efee2`). Run
`mlxf_toy_seam` brought the three toys to this shape (2026-11-26).

1. **Three classes of toy file.** `scripts/toy_seam.txt` gives every `mlxf_toy_*` file that is not a tester its
   class, and rule `seam` of `scripts/check_rules.py` holds the ledger to the files.

   | Class | What it is | What it may import |
   | --- | --- | --- |
   | host | a parent module, a host submodule, a driver | no MLX name: not `mlxf`, not a generated module, not a device module. It compiles without the library |
   | glue | a submodule of the class named `<host unit>_mlx` | `mlxf` and device modules, inside its one `#ifdef USE_MLX` branch only |
   | device | a module (with its submodules) that holds MLX state and kernels: a workspace, the device PCG engine | no host module of a toy class, except `mlxf_toy_device_work` and, for a device module `<stem>_mlx`, its own host half `<stem>` |

2. **One opaque component.** `mlxf_toy_device_work` declares `type, abstract :: device_work` with one deferred
   binding, `kill`. A class holds its device state as `class(device_work), allocatable` (the calculator's `ws(:)`
   is an array of two). The workspaces extend the type.
   - A holder calls `kill` on every element before it deallocates. The release of MLX handles never rests on
     the finalization of a polymorphic component.
   - What one class hands another on the device crosses as `class(device_work)` too: the projector's bank of
     sections (`projector_bank`), the reconstructor's operator (`get_pcg_operator`). The receiver resolves the
     dynamic type with `select type`; a wrong type is a refusal with a message.
3. **The glue's form.**
   - A glue procedure is a module procedure named `<host procedure>_mlx`, private to the class, declared in the
     parent in one interface block headed "MLX".
   - The host procedure's whole knowledge of the device is a guarded call, `if( self%l_mlx ) call
     <name>_mlx(self, ...)`. No dummy of such an interface has an MLX type.
   - A glue file holds its body under `#ifdef USE_MLX` and, under `#else`, stubs that set the status and the
     message "built without MLX". `USE_MLX` is set on `mlxf_test_exec`, always; it appears in glue files only,
     once per file.
   - The twin `<name>_mlx` of a mirrored procedure may keep SIMPLE's dummy list (rule `arity`).
4. **The backend is chosen at `new`,** from the member `l_mlx` of the toy's `parameters` record (an addition:
   the name of SIMPLE's parameter is the maintainer's). It defaults to true. No environment variable is read.
   Every toy class has both backends: no `new` answers "the toy has no host route". A host route is plain Fortran
   in single precision under OpenMP in the shape of SIMPLE's procedure, with FFTW (`mlxf_test_fftw`, test code
   only) where it transforms; it is held to its toy's oracle at a bound frozen before it was timed, and it is the
   toy's CPU route of one workflow of `scripts/run_workflow.sh` (`match`, `reproject`, `pose`, `insert`, `pcg`),
   beside which the same workflow runs with the GPU ([the comparison](../algorithms/13_cpu_and_gpu.md)). A host
   route's time is the toy's; none is SIMPLE's. The routes, class by class:
   - The polar calculator has a host route: `score_block_posterior` is a miniature of SIMPLE's block kernel in
     single precision, and `fill_tab_range` selects once between the host branch (the blocks under
     `!$omp parallel do`, as SIMPLE's) and the MLX branch (serial submission and collection). The member `l_fft`
     of `parameters` (default false) chooses the host route's inverse transform of a pair's bins: the toy's
     direct sum, whose bits every existing table and digest holds, or FFTW's in single precision
     (`mlxf_test_fftw`, test code only), planned as SIMPLE's block kernel plans it (a particle's tile of
     `PFTC_BLOCK_NR` rows per execution, one plan shared by the team, each thread on its own buffers). With
     `l_fft` the host route is held to the oracle at the direct sum's bounds and is timed, as the toy's CPU route
     of the workflow `match` (`scripts/run_workflow.sh`); no speed of SIMPLE's is claimed from it. Without FFTW a
     calculator asked for `l_fft` is refused with the message that names the install. `l_fft` also chooses the
     memoization's forward transforms of the particles and of the host route's references, on either backend
     (the memoization is host code): FFTW's batched transforms of a particle's or a reference's rings, one plan
     shared by the team and each thread on its own buffers, as SIMPLE memoizes; the direct sums in double stay
     the default. A pair's distances and the draw from its row are SIMPLE's single-precision arithmetic:
     the norm's reciprocal rounded once, the posterior's weights by SIMPLE's fast exponential, their compensated
     total and running sums, and the pair's variate rounded to single precision.
   - The projector has a host route: `pad_fft` is FFTW's forward 3D transform in single precision divided by
     M³ (planned at `new`, as SIMPLE's image plans), `expand_cmat` fills SIMPLE's `cmat_exp` on the host by the
     cyclic maps with the Friedel mate, under the team, and `fproject_polar_batch_opt` gathers every sample from
     its 27 voxels in `fproject_polar_batch_opt_kernel`, one direction per iteration of the team's loop, with the
     device kernel's window arithmetic in single precision. `vol_pad2ref_pfts_opt` then sets the calculator's
     references on its host route. The forms, the tiles and the resident bank are the MLX backend's and are
     refused on the host; without FFTW a projector on the host backend is refused with the message that names
     the install. The route is held to the projection oracle at the fixtures' and the chain's frozen bounds and
     is timed as the toy's CPU route of the workflow `reproject`; no speed of SIMPLE's is claimed from it.
   - The PCG reconstructor `reconstructor_pcg` has a host route. Its five operator procedures (`mask_mul`,
     `apply_normal`, `apply_normal_kernel`, `apply_precond`, `dot_real_volume`) take and return SIMPLE's host
     arrays on both backends. On the MLX backend each sends its volume to the device, applies the device form
     and brings the result back. On the host backend they are SIMPLE's: the volume is embedded at the centre of
     the padded cube and transformed by FFTW in single precision (the two plans of the cube at twice the box are
     made at `new`, for `nthr` threads), the half spectrum is multiplied by the kernel's or the preconditioner's
     spectrum under the team, transformed back and cropped; the inner product is SIMPLE's, float32 sums along
     the lines of the first dimension added in double in line order. `set_raw_accum` keeps the accumulators on
     the host and `end_accum` makes the right-hand side, both spectra and the ridge's scale there (SIMPLE's
     `fold_and_ifft`, `finalize_density_accum`, `finalize_khat`, `calibrate_kernel`); `solve_accum` solves with the
     host engine. The host route also accumulates, as SIMPLE's workers do (`prep_particles`, `set_sym`,
     `begin_accum`, `accumulate_batch`, in the submodule `mlxf_toy_reconstructor_pcg_accum`): prepared planes
     (the transfer times the particle and the squared transfer) go into the padded lattice's full-range
     accumulators through the three-tap window, by SIMPLE's per-particle loop over slabs or by its batch walk,
     in which each thread owns a range of layers for a whole chunk of the batch; both give the same bytes at every
     team, and `end_accum` folds the open accumulators first. The MLX backend refuses `begin_accum` and takes
     summed accumulators. `get_pcg_operator` hands out the operator on
     device vectors and is refused on the host backend, whose operator is the five procedures. Without FFTW a
     reconstructor on the host backend is refused with the message that names the install. The route is held to
     the reconstruction oracle at the device route's frozen bounds and is timed as the toy's CPU route of the
     workflow `pcg`; no speed of SIMPLE's is claimed from it.
   - The Cartesian calculator `cartft_calc` has a host route: `set_ref` transforms the padded weighted cube with
     FFTW in single precision (planned at `new`) and expands it on the host under the team, so that a tap needs
     no wrap and no conjugate; `pose_normal_terms` is the evaluation of one particle at one pose in SIMPLE's loop
     over the half plane of the slot's band (the rows and the shift's phase tables in double precision rounded
     once, the 27-voxel gather with its derivatives and each pixel's products in single precision, the 23 or 27
     sums as float32 partials per SIMPLE's 64 pixels added in double with the centre pixel in double, the
     correlation in SIMPLE's residual form, SIMPLE's finalisers), and `pose_normal_terms_batch` runs one entry per
     iteration of the team's loop. The Euclidean host partials use float32 compensation to retain small terms;
     this differs from SIMPLE's OpenMP SIMD reduction and is recorded in the mirror ledger. On the host each slot
     is evaluated on its own band and objective (the batch's common
     band is the device's need); the forms, the tiles and the kernel's launch are the MLX backend's and are
     refused. Without FFTW a calculator on the host backend is refused with the message that names the install.
     Its optimizer `cartft_pose_opt` is host code with no device state and no switch of its own: on a calculator
     with device state it runs the transactions of a batch in lockstep, on one without it evaluates the seeds and
     then carries each particle's solve to its end on one thread of the team (one particle per iteration, as
     SIMPLE's thread does), so that a particle's result depends neither on its batch nor on the team; it reports
     the calculator's refusal. The route is held to the pose oracle at the device route's frozen bounds and is
     timed as the toy's CPU route of the workflow `pose`; no speed of SIMPLE's is claimed from it. The
     optimizer's resumable engine `mlxf_toy_lm_solver` (SIMPLE's `lm_solve` with the evaluation the caller's)
     runs without MLX in the off-state program on a quadratic (`mlxf_toy_cartft_lm_quadratic`).
   - The polar continuous solve has a host route. `polarft_cont_calc` cuts a section and its two tilt derivatives
     from the Cartesian calculator's host references (`gather_ref`) in single precision, one section cache per
     thread of the team at `new`, cut again only when a tilt changes. The polar calculator's continuous evaluators
     are SIMPLE's in its order and precision: FFTW's ring transforms in single precision on each thread's own
     buffers, the series evaluated in double precision, the matrices' direct sums in double precision. They read
     rings kept resident only after `new_grad_work`, so no other use of the calculator changes. `pftc_shsrch_grad`
     solves on the engine of the pose optimizer with `opt_lm`'s bounded problem and SIMPLE's transaction; its batch
     entries carry each solve to its end on one thread of a team, so that a solve's result depends neither on its
     batch nor on the team. Without FFTW the evaluators are refused with a message, and the searches evaluate
     nothing. The route is held to the polar continuous oracle (`mlxf_oracle_polar_cont`) and timed by
     `bench_polar_solve`; no speed of SIMPLE's is claimed from it.
   - The polar continuous solve has a device route beside it, in the polar toys' device submodules: the rings of the
     references and the particles' terms resident, the cut on the Cartesian bank, the three evaluations as a graph
     (`mlxf_toy_polarft_workspace_grad`), and the glue that answers a round of trial points
     (`mlxf_toy_polarft_grad_mlx`). The search's batch entries advance every active solve to the point that needs an
     evaluation, evaluate all of them in one round of tiles (a tile is padded with its last entry, so that no entry's
     bits depend on its round or on the tile's size; each solve and each form has its own tile, a constant of the test
     library), and answer every solve; the objective, gradient, matrix, prior and every
     decision of `lm` stay on the host in double precision. Real columns are transformed as complex, since MLX's real
     transform on the GPU pairs two columns. The shift evaluation has one fused kernel
     (`mlxf_toy_polarft_workspace_fused`) and the view's cut another (`mlxf_toy_cartft_workspace_fused`), asked of a
     round with `set_eval_form`, run on the GPU only and replaced by the graph form for a tile where the device is not
     the GPU or MLX refuses the source; both passed the 1.30 asked at one process and at three, each at its own tile.
     The joint solve has only the graph form. The
     device route is held to the same oracle at the device's frozen terms, with the device's terms on seeds 2 and 3
     judged at four times seed 1's, and to bit repeatability over rounds, tiles, batches and teams.
   - The gridding reconstructor `reconstructor` (with its driver `calc_3Drec`, module `mlxf_toy_matcher_3drec`) has a
     host route: `insert_plane_oversamp` is SIMPLE's loop in single precision with its colours of h lines under the
     team, every `a b + c` one rounding, with `compress_exp` and `sampl_dens_correct` in plain Fortran. The batch
     entry `insert_planes_batch` is SIMPLE's, with its dummy list (the weights in `ws`; `nslabs` and `axis` report
     the slabs taken) and its slab rule: the expanded lattice is cut along its second or third index into
     `min(n/3, REC_SLABS_PER_THR * team)` slabs of equal thickness, on the axis whose heaviest slab is estimated
     from the planes' normals to hold the smaller share of a plane (the third on a tie), each slab has one owner,
     and the owner walks the batch in SIMPLE's order and adds only its slab's voxels, which gives the bits of the
     plane by plane loop at every team size. A team of fewer than `REC_SLAB_MIN_THR` threads, and a batch whose
     heaviest slab would hold more than `REC_SLAB_MAX_LOAD` times a thread's share, inserts plane by plane. The
     worker `insert_planes_slabs` is public, its layout (`slab_layout`) given by the caller, so that the tester
     forces axes and layouts; the toy keeps its pinned roundings and its team from `nthr`. The host route is the
     float32 comparator of SIMPLE's order, which the device's pull reproduces bit for bit, and it is timed as the
     toy's CPU route of the workflow `insert` (`scripts/run_workflow.sh`; no speed of SIMPLE's is claimed from it);
     the off-state program writes its table (`mlxf_reconstructor_host_fixture`), which
     `scripts/check_toy_offstate.sh --exec` compares with `mlxf_test_exec suite=reconstructor_host`.
5. **A device engine beside a host module.** Where SIMPLE's module would gain a device engine beside its host
   one, the toy has two modules: `mlxf_toy_pcg_solver` is SIMPLE's host engine (the abstract `pcg_operator` on
   contiguous rank-1 host vectors, `pcg_solve` with its scalars and inner products in double, and the record
   `pcg_solver_outcome`), and the device module `mlxf_toy_pcg_solver_mlx` has the operator and `pcg_solve` on
   device vectors, which fill the same record. Both stand beside `simple_pcg_solver` in the mirror ledger; a
   module that needs both engines renames one on import. Where SIMPLE stops (sizes, options, a zero right-hand
   side, a preconditioner that is not positive), both engines return with the solution as it came and the
   reason in the record.
6. **The build without MLX is proved by the compiler.** `test/offstate/` is a CMake project of its own: the
   host and glue files the seam ledger names, compiled without `USE_MLX`, with no path to the library's modules
   and no link to it. `scripts/check_toy_offstate.sh` builds it in Debug and Release and runs its program,
   which fills the polar host route's table and asks every class for the MLX backend (each refuses with the
   stub's message). With `--exec` the table equals, byte for byte, the one `mlxf_test_exec` writes on the host
   backend. `scripts/release_gate.sh` runs the check; it is not a CTest entry.
7. **A new toy class enters in this shape.** The change that adds it gives its files their lines in both
   ledgers, adds its cycles and refusals to sub-suite `seam`, and has the off-state program ask it for the MLX
   backend. A `pending` line is not available to new code: `SEAM_PENDING` is 0.
