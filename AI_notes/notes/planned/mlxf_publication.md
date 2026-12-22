# Publication: mlx-fortran in Computer Physics Communications

Status, 2026-12-22. **Draft.** Decisions 2 and 4–12 await review. Section 12 covers the
release and announcement. Check the [announcement draft](mlxf_0.1.0_announcement.md)
against the tagged commit before either post. No tag, DOI or posting is implied by the draft.

References below to bundling or rerunning the prototypes are superseded by
[their retirement](../completed/mlxf_toy_retirement.md). Cite the archived revision for those
measurements and use SIMPLE directly for application results.

Original brief, 2026-11-27, written in the session at Hans's request ("Draft a plan, with a working title
and an abstract, and a todo list ... I am happy with computer physics communications"). The venue and the case
studies' owners are ruled (decisions 1 and 3: Hans the electron microscopy, as the PCG reconstruction; Afan
the fluid dynamics; Ruben the molecular dynamics). The other decisions carry a recommendation each and wait
for his ruling. This is a plan for a
paper, not for an agent run: each run it starts (SIMPLE's integration, the mini-app ports, the NVIDIA
measurements) gets its own plan by [how2write_agent_plans](../../guides/how2write_agent_plans.md).

Amended 2026-12-03 (Hans, on an outside advice text he pasted: "This needs to be integrated with our publication
plan"): the release and its announcement to the Fortran and MLX communities (section 12), what each case study
shows of the library (section 5.5), a small form of each case study that runs anywhere (section 5.0, item 8), a
citation file, and decisions 13 to 18. The advice was checked against the repository first: section 12.2 lists
which of its statements the announcement and the paper may use, and how. Decisions 13 to 18 were ruled as
recommended the same day (Hans: "Rule as recommended"); decisions 2 and 4 to 12 still wait.

Sources of the framing: the two proposals of November 2026 (`~/Documents/Mac_scientific_case.docx`,
`~/Documents/Desktop_Macs_for_Cancer_Molecular_Discovery.docx`), the literature survey of the same session
(section 11) and the measurements in this repository (section 4).

## 1. Working title

**mlx-fortran: GPU computing for modern Fortran on Apple silicon and NVIDIA through MLX**

Alternatives, if the case studies carry the paper more than the library:

- Scientific Fortran on the Apple silicon GPU: cryo-EM, fluid dynamics and molecular dynamics with mlx-fortran
- Unified-memory GPU acceleration of legacy-free Fortran: the mlx-fortran library and three case studies

## 2. Abstract (draft)

Numbers in brackets are not measured yet; section 4 says what is in hand.

> Much of the simulation software of physics, chemistry and the Earth sciences is written in Fortran, yet no
> Fortran compiler offloads to the GPU of Apple silicon, and MLX, Apple's open-source array framework, has
> interfaces for Python, Swift, C++ and C but none for Fortran. We present mlx-fortran, an MIT-licensed library
> that gives modern Fortran programs MLX's lazily evaluated arrays, automatic differentiation, graph
> compilation and custom GPU kernels, while keeping Fortran's own view of data: column-major arrays, 1-based
> dimensions and indices, and the names of the Fortran intrinsics (`matmul`, `sum`, `exp`). A layer generated
> from MLX's C headers binds the C API through `iso_c_binding`; a hand-written layer manages handle lifetime
> with finalizers and defined assignment, checks the status of every call, and never lets an MLX error end the
> host program from inside C++. On the unified memory of Apple silicon the CPU and the GPU share one pool, so a code keeps its
> host logic, including the steps that need double precision, and moves selected single-precision kernels to
> the GPU without explicit transfers; through MLX's CUDA backend the same source runs on NVIDIA GPUs. We evaluate
> the library on three applications: the regularized three-dimensional reconstruction of the cryo-EM package
> SIMPLE, solved by preconditioned conjugate gradients, [Afan's fluid-dynamics example], and [Ruben's
> molecular-dynamics example]. On a Mac Studio
> with an M5 Ultra the GPU paths are [x to y] times faster than optimized OpenMP Fortran on all cores of the
> same machine, agree with double-precision references within [e], and change [n] lines of the original
> codes; on an NVIDIA [Blackwell] GPU the same Fortran runs [z] times faster than [the baseline]. We discuss
> which classes of Fortran codes, those that tolerate single or mixed precision, can adopt the approach, and the
> limits set by the absence of double precision on Apple GPUs.

About 250 words; CPC's limit and form to be checked (todo P0).

## 3. CPC program summary (draft)

CPC's Computer Programs in Physics section asks for a program summary beside the abstract. Fields as remembered,
to be checked against the current Guide for Authors (todo P0):

| Field | Draft |
| --- | --- |
| Program title | mlx-fortran |
| Developer's repository link | [public URL, after the release, decision 10] |
| Licensing provisions | MIT |
| Programming language | Fortran 2018 (GNU Fortran 14 or newer), with a generated C-interoperable layer; Metal and CUDA kernel sources |
| Nature of problem | Fortran codes have no route to the GPU of Apple silicon, and no array-level route to GPUs that keeps Fortran's memory order and indexing |
| Solution method | Bindings to MLX through mlx-c: lazy device arrays in Fortran's view, function transforms (gradients, compilation), custom kernels, unified memory on Apple silicon, the CUDA backend on NVIDIA |
| Restrictions | Use the CPU device for float64; GNU Fortran only so far; the uses the quickstart lists as unsupported |
| Additional comments | Validated on two Apple GPU generations (M2 Ultra, M5 Ultra), on Linux CPU, and on NVIDIA Blackwell. The tests include independent double-precision host references |

## 4. The argument, claim by claim

Every claim of the paper is listed with its evidence. "In hand" means measured and recorded in this
repository; the rest is to measure. A claim without evidence by submission is cut, not softened.

| # | Claim | Evidence | Status |
| --- | --- | --- | --- |
| C1 | No other maintained route takes Fortran to the Apple GPU | Survey (section 11): no Fortran binding to Metal or MLX found; an attempt to wrap Metal for Fortran abandoned; LLVM's OpenMP offload to Metal discussed, not shipped | In hand; re-check before submission |
| C2 | The library keeps Fortran's view and is safe to use | [Binding contract](../../../docs/reference/binding_contract.md); generated C layer; lifetime, errors, threads; the static gate's rules | In hand |
| C3 | It is correct | Independent double-precision host references. See the [upgrade results](mlxf_mlx_0325_upgrade.md) for numerical checks and limits by device. | Check the claimed configurations against the release commit |
| C4 | It is fast on real science, against an honest baseline | Cryo-EM: the PCG reconstruction on the GPU is measured (K8), SIMPLE's CPU solve at the same boxes is not; supporting: dense scoring 4.69 times SIMPLE on all 30 cores of the M5 Ultra, standalone rates (M2 Ultra 4.29 to 4.55) ([milestone 1](../completed/mlxf_milestone1_report.md)); CFD and MD: to measure | Partly in hand |
| C5 | The same Fortran runs on NVIDIA | [Blackwell visits](mlxf_cuda_blackwell.md) and [current pin](mlxf_mlx_0325_upgrade.md). The new FFT energy check still needs a CUDA run. | Library demonstrated, case studies pending |
| C6 | Porting is cheap | Lines changed, procedures touched, effort, per case study | To measure |
| C7 | The approach reaches codes beyond cryo-EM, bounded by precision | Section 6's table, with its references; the three case studies as instances | To write, with references verified |

Measured results in hand that the paper may use, each with its baseline stated as recorded:

- Dense polar scoring: the GPU alone scores 4.69 times what SIMPLE's `block_prod` scores on all 30 cores,
  spreads 0.33 % and 1.16 % (M5 Ultra; standalone rates, not concurrent use).
- Fourier-Bessel shift maps: 0.971 and 0.683 of SIMPLE's 30-core rate, a negative result to report as one.
- Interference: a concurrent 30-thread memory-streaming load slows the GPU path by 18 %.
- Reprojection (K2): the fused gather is 24 times the graph form of the same computation; this is a kernel-form
  result, not a speedup over SIMPLE ([report](../completed/mlxf_kernel_k2_report.md)).
- PCG reconstruction (K8): 0.084 to 0.105 s at a padded 320³ grid and 0.33 to 0.41 s at 512³ at SIMPLE's 2 and 5
  iterations, iterates within 6e-6 of the oracle; 24 to 36 times MLX's own CPU device on one core; SIMPLE itself
  not measured ([report](../completed/mlxf_kernel_k8_report.md)).
- Reference lists (K3): the list route 2.49 times the dense fill at a 10-degree cone, the pair-list kernel 3.65
  times the list route ([report](../completed/mlxf_kernel_k3_report.md)).
- The five archived workflows in [the benchmark records](../../../benchmarks/README.md): CPU time over GPU time for a whole
  pass at box 160, as `nparts` processes of `nthr` threads sharing the GPU. On the M2 Ultra (3 × 8), the M5 Ultra
  (3 × 10) and the RTX PRO 5000 Blackwell (6 × 8): `match` 10.6, 13.4, 19.4; `reproject` 6.9, 5.9, 4.7 (4 × 8);
  `pose` 4.3, 5.0, 4.4; `pcg` 4.6 (1 × 24), 3.1 (1 × 30), 5.5 (1 × 8); `insert` 0.67, 0.83, 1.16. The baseline is
  the miniatures' own OpenMP route, not SIMPLE, and each column is a machine against its own cores, never one
  machine against another ([what the measurements mean](../../../docs/algorithms/13_cpu_and_gpu.md)).
- The connected chain (references, matching, pose, insertion, PCG; M5 Ultra, seconds a pass): 22.5 on the CPU
  route against 5.56 with the GPU at one process of 30 threads (4.05 times), 10.6 against 1.68 at three of ten
  (6.3 times); the same baseline as the workflows
  ([report](../completed/mlxf_hybrid_workflow_batch_b_report.md)).

Only the first three compare with SIMPLE's CPU code. The PCG reconstruction, the electron-microscopy case
study, has its GPU side measured but no CPU baseline yet (P2's first item). The paper's headline numbers come
from phases P2 to P5.

## 5. Case studies

Three case studies, three owners (decision 3). Each delivers what section 5.0 lists, so that the paper can set
them side by side.

**5.0 What every case study delivers** (to share with Afan and Ruben, todo P0)

1. A Fortran original that runs on the CPU with OpenMP, and whose license allows the port's publication.
2. A float64 run of the original as the reference; the mlx-fortran port in float32 (float64 accumulation on
   the host where a quantity needs it), with the physical checks of its field (below) against that reference.
3. At least three problem sizes, the largest near the memory a discrete GPU would not hold, if the problem
   allows it.
4. Timings on the same Mac (the M5 Ultra): the original on all cores, the port on the GPU, the port on MLX's
   CPU device; best of several runs with the spread; the protocol frozen before the runs (decision 7).
5. Peak memory and energy per run (decision 9).
6. The port's size: lines changed, procedures touched, and the time it took.
7. The same port on the NVIDIA GPU (P5), against the original's OpenACC or `do concurrent` version where one
   exists.
8. A small form of the case study that runs anywhere (decision 16): one program that needs only the installed
   `mlxf`, builds its initial state itself (no input file, no data set), ends in under five minutes on a laptop
   Mac, and passes or fails on the physical checks of its field. It is the smallest point of the case study's
   figures, so that a reviewer reproduces the shape of each figure without the large machine.

**5.1 Electron microscopy: SIMPLE's PCG reconstruction** (Hans).

- What: the regularized reconstruction of a 3D map from its Fourier accumulators, solved by preconditioned
  conjugate gradients at SIMPLE's 2 (production) and 5 (final map) iterations: the operator and its
  preconditioner as 3D FFTs, spectral products and vector updates, with the volumes resident in unified memory.
- In hand: the toy `reconstructor_pcg` (K8) runs SIMPLE's assembly and solve, from the raw accumulators to the
  shipped map, in 0.084 to 0.105 s at a padded 320³ grid and 0.33 to 0.41 s at 512³ on the M5 Ultra's GPU,
  iterates within 6e-6 of the double-precision oracle, maps bit for bit repeatable
  ([report](../completed/mlxf_kernel_k8_report.md)).
- Missing: SIMPLE's own CPU solve at the same boxes, on all cores and as its part processes run it; then the
  solve inside SIMPLE (roadmap rank 4) and the reconstruction step timed in a refinement on the BENCH data sets.
- Agreement: the GPU map against SIMPLE's CPU map (FSC, real-space correlation), within the spread of repeated
  CPU runs.
- Option: the dense polar scoring (4.69 times SIMPLE's 30 cores) as a second, supporting EM result.

**5.2 Fluid dynamics** (Afan).

- Afan chooses the example. Candidates, if they help: miniWeather (compressible atmospheric flow, finite
  volumes; Fortran versions with OpenMP, OpenACC and `do concurrent`, to be confirmed), which ties the paper to
  weather and climate; CloverLeaf (2D compressible Euler), the most widely ported mini-app in
  performance-portability studies.
- Physical checks: conservation of mass and energy, the final fields against the float64 run.

**5.3 Molecular dynamics** (Ruben).

- Ruben chooses the example. A candidate, if it helps: the Lennard-Jones programs of Allen and Tildesley's
  *Computer Simulation of Liquids* (Fortran 2008; license to check), with cell lists and velocity Verlet.
- Physical checks: energy drift over a long run, the radial distribution function against the float64 run.

**5.4 Optional: a learned scoring function (XEMA).** Shows gradients through Fortran (`mlx_value_and_grad`),
which directive-based routes do not offer. Only after XEMA's public release (planned January 2027; decision 5).
If the molecular dynamics takes its forces from the gradient of the energy (section 5.5, decision 18), the paper
has that demonstration without waiting for XEMA.

**5.5 What each case study shows of the library** (decision 18; to share with Afan and Ruben beside section 5.0)

The three fields are chosen to differ in what they ask of an array library, so that the paper shows a
general tool and not a wrapper for one field. The second and third rows are an offer to their owners, who choose
the code (decision 3); nothing in them is measured.

| Case study | Computation | What it shows of the library | State |
| --- | --- | --- | --- |
| Electron microscopy | Batched FFTs in one to three dimensions, dense products (the polar scoring), spectral products and vector updates (the PCG), gathers at computed coordinates (reprojection) | Transforms, `matmul`, volumes resident in unified memory, a fused custom kernel against the graph of the same computation (K2, K3) | Measured (section 4) |
| Molecular dynamics | Pair or cell lists; gathers of positions and scattered sums of forces; the forces as the gradient of the potential energy | `mlx_take` and `mlx_gather`, `mlx_scatter_add`, `mlx_value_and_grad` against the analytic forces (which are also its check), a custom Metal or CUDA kernel against the graph form | To choose and measure |
| Fluid dynamics | Stencil updates on a periodic or bounded grid, time stepping | `cshift`, `mlx_slice` and `mlx_slice_update`, `mlx_compile` of the step, the largest grid unified memory holds (section 5.0, item 3) | To choose and measure |

Two cautions for the owners. Forces by automatic differentiation cost more than analytic ones, so the paper
reports both and says which a user should take. A scattered sum is not promised to repeat bit for bit, so the
energy drift is judged over repeated runs.

## 6. Which fields, and the precision bound

The paper's broad claim is bounded by single precision. The discussion carries a table of this form, every row
backed by a reference verified before submission:

| Field | Precision practice | Fit |
| --- | --- | --- |
| Cryo-EM, electron tomography | Single precision on GPUs is the norm (RELION, SIMPLE's own kernels) | Direct; case study 5.1 |
| Molecular dynamics | Mixed precision on GPUs is the norm (GROMACS) | Direct; case study 5.3 |
| Weather and climate | Single precision in operational forecasts (ECMWF's IFS); reduced precision an active field | Good; case study 5.2 if Afan's example is atmospheric |
| Lattice field theory, sparse solvers | Mixed-precision solvers: an outer double-precision loop on the CPU, inner single-precision work on the GPU | The unified-memory pattern; no case study |
| Crystallography | FFT-heavy single-precision steps exist; refinement mostly double | Partial |
| Quantum chemistry | Mostly double precision; mixed-precision methods are research | Limited; say so |

## 7. Decisions

1. (2026-11-27, Hans: "I am happy with computer physics communications") **Venue: Computer Physics
   Communications**, the Computer Programs in Physics section, which deposits the code with the paper.
2. **Working title** as in section 1. Recommendation: keep it; switch to the first alternative only if the
   case studies outweigh the library at the draft.
3. (2026-11-27, Hans: "Ruben was going to provide an example from molecular dynamics and Afan was going to
   come up with an example from fluid dynamics. I will do electron microscopy (PCG reconstruction)") **The
   case studies and their owners.** Each owner chooses the code; section 5.0 is what each delivers.
4. **Section 5.0 is the common protocol of the three case studies.** Recommendation: agree it with Afan and
   Ruben before any of them measures, so that the tables compare like with like.
5. **Three case studies, not more.** SINGLE, XEMA and the polar scoring only as supporting results, if each
   costs little; the paper does not wait for them.
6. **Third-party ports live outside the library tree**, in a separate repository that consumes the installed
   package (license separation; it also shows the installed use). SIMPLE-shaped toys stay in `src/test/`.
7. **Baselines.** Each case study against (a) the original code with OpenMP on all cores of the same Mac,
   (b) MLX's CPU device, and on NVIDIA (c) the mini-app's own OpenACC or `do concurrent` version where it exists.
   Never against a single core alone. Protocols (sizes, repetitions, spreads, the decision rule) frozen before
   the runs they judge, as the house rules require.
8. **NVIDIA results before submission** (CUDA Part C). Recommendation: yes. They turn "a niche platform" into
   "one source for Apple and NVIDIA", and the proposals promise them.
9. **Energy** measured on the Mac (`powermetrics`, as Hübner et al. do) and on NVIDIA (`nvidia-smi`), reported
   per result. Recommendation: yes, it is cheap and a strength of the platform.
10. **A tagged release with a DOI (Zenodo) at submission**, the public repository named in the program summary.
    The tag is Hans's decision, outside the plans. Its timing is amended by decision 13.
11. **A preprint on arXiv (physics.comp-ph, cross-listed to cs.MS) at submission.** Recommendation: yes, after
    checking CPC's current preprint policy.
12. **Authorship and acknowledgment of the MLX team** (the collaboration the proposals describe). Hans's
    decision; no recommendation.

Decisions 13 to 18 were added on 2026-12-03 from the advice Hans pasted. Hans ruled all six as
recommended the same day ("Rule as recommended").

13. **Two releases at two moments** (amends decision 10). The advice puts the tag, its DOI and the announcement
    before the paper; decision 10 put them at submission. Ruled as recommended: both. Version 0.1.0 is tagged, archived
    and announced when section 12.1's stage A is met; the paper cites the later release its numbers were measured
    on, by that version's DOI, and the README and the citation file carry the DOI of all versions.
    - For: the repository is public already, so the announcement discloses nothing; a dated DOI supports claim
      C1; outside readers are what P1 still lacks.
    - Against: questions and issues from strangers reach one maintainer while the integration and the card's
      second visit run, and the API will still change (the README says so).
    - When to tag stays Hans's decision, outside the plans; this decision only says what follows a tag.
14. **The announcement says what the tagged commit's README and release notes say, and no more.** Section 12.2
    is the wording, statement by statement. Ruled as recommended: yes. The same rule as section 4's for the paper: a
    statement without evidence is cut, not softened.
15. **The MLX team hears before the public does.** The engineers Hans is in contact with read the announcement's
    text, and the open items of [the questions](apple_questions.md) that it touches, before
    the post on MLX's discussions. Ruled as recommended: yes; it belongs with decision 12.
16. **A small form of the fluid dynamics and of the molecular dynamics in this repository**, beside the ports
    of third-party codes, which stay outside (decision 6 is kept: their licenses are not ours). Ruled as recommended:
    yes, under four conditions.
    - Each is written new under the MIT license, by or with its owner, as section 5.0's item 8 describes.
    - It is a consumer of the installed package, in the project that holds the examples today
      (`test/consumer`, which the install check compiles and runs and the README builds as `build_examples`),
      not in a new `examples/` tree: one pattern, and no script, rule or page that names the directory moves.
      The README gains an "Examples" paragraph that lists them. A top-level `examples/` was the alternative, not
      taken.
    - A wrapper it needs enters the library by the binding skill's rule, as a demonstrated need.
    - It waits for its owner's choice of code (P3, P4), so that it is the small form of the case study and not
      a second example.
17. **A `CITATION.cff` at the root**, so that GitHub shows how to cite the software. Ruled as recommended: yes,
    written at the tag: the authors are decision 12's, the version and date the tag's, the DOI Zenodo's once the
    first archive exists; a `preferred-citation` of the paper is added when there is one.
18. **Section 5.5 is offered to Afan and Ruben with section 5.0**, the forces by automatic differentiation
    among it. Ruled as recommended: yes, as an offer; the owners choose (decision 3).

## 8. Paper outline

| Section | Content | Length |
| --- | --- | --- |
| 1 Introduction | Fortran's place in simulation; GPUs on Apple silicon; the gap (C1) | 1 page |
| 2 Background | MLX (lazy graphs, unified memory, transforms, custom kernels, CUDA backend); Fortran's GPU routes (OpenACC, OpenMP offload, `do concurrent`, CUDA Fortran, bridges such as FTorch); Apple silicon in HPC | 1.5 pages |
| 3 Design | Led by the three points a reviewer of Fortran's C interoperability looks for: Fortran's memory order kept by reversing the shape, with no element moved; the C layer generated from the linked headers and checked against an independent list of their names; handle lifetime under gfortran by counted references, finalizers and defined assignment, with the unsupported uses stated. Then: indices; errors that never exit; devices, threads, precision; transforms and custom kernels; what is refused and why | 3 pages |
| 4 Validation | Host oracles; the test suite; two GPU generations, Linux, CUDA; reports to the MLX team ([questions](apple_questions.md)) | 1.5 pages |
| 5 Case studies | Section 5.5's table first (what each field asks of the library); 5.1 to 5.3: method, port, accuracy, speed, memory, energy, effort; the results where the CPU stays faster (insertion on a shared Mac GPU, the shift maps) reported beside the gains | 5 pages |
| 6 Portability | The same sources on NVIDIA; what changed (kernel sources only) | 1 page |
| 7 Discussion | Section 6's table; limits (no GPU double precision, GNU Fortran only, the unsupported uses, compiler defects worked around); what MLX could add | 1.5 pages |
| 8 Conclusions | | 0.5 page |

## 9. Todo list

Each phase ends at its exit. Phases P2 to P5 can overlap; P6 needs them all.

**P0: framing** (now)

- [ ] Hans rules decisions 2 and 4 to 12 (13 to 18 were ruled on 2026-12-03).
- [ ] Sections 5.0 and 5.5 sent to Afan and Ruben and agreed; each names the code of their example and its
      license, and says whether the small form of item 8 is theirs to write.
- [ ] Read CPC's current Guide for Authors and the Computer Programs in Physics requirements: program summary
      fields, code deposit (repository, test cases, expected output), abstract and paper length, preprint policy.
- [ ] Verify every reference of section 11 marked "to verify", and add the missing details (authors, volumes,
      DOIs).
- [ ] Fix the figure list: architecture diagram; the Fortran view against MLX's (indexing); one speed figure
      and one accuracy figure per case study; an energy figure; the NVIDIA comparison.
- Exit: decisions ruled; requirements recorded in this note; reference list complete.

**P1: the library ready to be cited**

- [ ] Close or document every item of the README's "Before relying on it".
- [x] Public repository (`github.com/hael/mlx-fortran`).
- [ ] `CITATION.cff` at the root (decision 17).
- [ ] The repository switched on in Zenodo before the release is made, so that the release is archived; the
      DOI then goes into the README, the citation file and the program summary.
- [ ] [The release notes](../../../docs/release_notes/0.1.0.md) brought to the commit that is tagged, with
      `scripts/release_gate.sh` and a green CI run on it, as the notes ask.
- [ ] Tagged release 0.1.0 (Hans; decisions 10 and 13).
- [ ] The quickstart, installed use and API reference read by someone outside the project.
- [ ] Optional: a build with a second compiler (LLVM Flang), or the restriction stated plainly.
- Exit: a reviewer can install the release with the pinned dependencies and run the examples.

**P1b: the announcement of 0.1.0** (section 12; after P1)

- [ ] The text drafted to section 12.2 and read by Hans: one short post with the platforms tested and the limits.
      Drafted 2026-12-03, one text for each place:
      [the draft](mlxf_0.1.0_announcement.md), with what must hold before it is posted; not read.
- [ ] The MLX team's contacts have read it (decision 15).
- [ ] Posted by Hans: Fortran Discourse; "Show and tell" on `ml-explore/mlx`.
- [ ] The questions and issues that come back sorted in the week after: a defect to its plan, a wish to the
      roadmap's candidates, a misunderstanding to the quickstart.
- Exit: both posts are up and what they brought back is recorded in the history.

**P2: electron microscopy, the PCG reconstruction** (Hans)

- [ ] SIMPLE's CPU solve timed at the K8 boxes (padded 320³ and 512³, 2 and 5 iterations) on the M5 Ultra, on all
      cores and as its part processes run it: the baseline K8 lacks.
- [ ] The protocol frozen (section 5.0): BENCH data sets, boxes, part processes and threads, repetitions, the
      acceptance range from repeated CPU runs.
- [ ] The solve in SIMPLE (roadmap rank 4, the reconstruction's share); the reconstruction step timed in a
      refinement; FSC between the GPU and CPU maps; peak memory; energy.
- [ ] Optional: the polar scoring as a supporting result (decision 5).
- Exit: the EM rows of the paper's tables, each with its baseline and spread.

**P3: fluid dynamics** (Afan)

- [ ] The code chosen and its license confirmed; the separate repository set up (decision 6).
- [ ] The port, and section 5.0's items 2 to 6.
- [ ] The small form (section 5.0's item 8, decision 16), in this repository.
- Exit: the CFD rows of the tables; the port published in the separate repository.

**P4: molecular dynamics** (Ruben)

- [ ] The code chosen and its license confirmed; the port in the separate repository (decision 6).
- [ ] Section 5.0's items 2 to 6.
- [ ] The small form (section 5.0's item 8, decision 16), in this repository.
- Exit: the MD rows of the tables.

**P5: NVIDIA** (CUDA Part B and Part C)

- [ ] Part B: CUDA twins of the kept kernels; Part C: the suite and the toys on Blackwell.
- [ ] The three case studies on the NVIDIA GPU, against the mini-apps' OpenACC or `do concurrent` versions where
      they exist and against SIMPLE's CPU run.
- Exit: the portability section's numbers.

**P6: writing and submission**

- [ ] Draft sections 1 to 4 early (they need no new measurement); 5 to 7 as results land.
- [ ] Figures; program summary; data-availability statement (BENCH data: deposit or describe access).
- [ ] Internal reviews (Claude and Codex, as for the code); a read by the MLX team.
- [ ] The release the paper's numbers were measured on, tagged, with its own DOI (decision 13).
- [ ] Submit to CPC; arXiv preprint (decision 11); deposit the code as CPC requires.
- [ ] The preprint announced where 0.1.0 was (section 12.1, stage D), and the paper added to `CITATION.cff` as
      the preferred citation.
- Exit: submitted.

## 10. Risks

- **Double precision.** Reviewers in chemistry and physics will raise it first. Answer: section 6's bound,
  the host-keeps-double pattern, and accuracy shown against float64 in every case study.
- **Concurrent use.** SIMPLE runs several part processes on one GPU; standalone rates overstate concurrent
  gains (the 18 % interference already measured). Measure the workflow as it runs.
- **One compiler.** GNU Fortran only; state it, or add Flang in P1.
- **Moving dependencies.** MLX and mlx-c change between releases; pin the versions in the paper and the deposit.
- **Three owners, three codes.** Results measured to different protocols cannot share a table: section 5.0,
  agreed before anyone measures (decision 4).
- **Licenses of the chosen codes.** Section 5.0's item 1 and decision 6.
- **Claims about Apple products.** State hardware facts from Apple's specifications only, and measured results
  only from our runs.
- **An announcement ahead of the paper.** It can promise what does not exist yet (the fluid and molecular
  dynamics), be read as Macs against NVIDIA (the table's columns are not that), and bring support work at a
  busy time. Answers: section 12.2's wording, decision 15, and P1b's last item.

## 11. References

Found in the session's survey (2026-11-27). Read from search results and abstracts, not full texts: verify each
before citing (P0).

*MLX and work built on it*

1. A. Hannun, J. Digani, A. Katharopoulos, R. Collobert, MLX: Efficient and flexible machine learning on Apple
   silicon, software (2023), <https://github.com/ml-explore/mlx>. No peer-reviewed paper exists; cite as software.
2. Benchmarking on-device machine learning on Apple silicon with MLX, arXiv:2510.18921 (2025),
   <https://arxiv.org/abs/2510.18921>. Introduces MLX-Transformers. Authors to add.
3. Profiling Apple silicon performance for ML training, arXiv:2501.14925 (2025),
   <https://arxiv.org/abs/2501.14925>. MLX against PyTorch MPS and CUDA. Authors to add.
4. Native LLM and MLLM inference at scale on Apple silicon, arXiv:2601.19139 (2026),
   <https://arxiv.org/abs/2601.19139>. vllm-mlx. Authors to add.
5. Double KV cache optimization on Apple silicon: Block-FP4, radial quantization, and fused Metal kernels,
   arXiv:2610.33076 (2026), <https://arxiv.org/abs/2610.33076>. Authors to add.
6. Qupertino: pure MLX array kernels versus hand-tuned Metal shaders for quantum circuit simulation on Apple
   silicon, arXiv:2609.19147 (2026), <https://arxiv.org/abs/2609.19147>. The listed date disagreed with the
   identifier; to verify.
7. Metal-Sci: a scientific compute benchmark for evolutionary LLM kernel search on Apple silicon,
   arXiv:2605.09708 (2026), <https://arxiv.org/abs/2605.09708>. Includes HMC, Ising, Grad-Shafranov, 3D FFT.
8. mlx-atomistic, molecular dynamics and DFT on MLX (alpha), software,
   <https://github.com/appautomaton/mlx-atomistic>. No paper.
9. Apple, Get started with MLX for Apple silicon, WWDC25 session 315 (2025),
   <https://developer.apple.com/videos/play/wwdc2025/315/>.

*Apple silicon for scientific computing*

10. C. Kenyon, C. Capano, Apple silicon performance in scientific computing, IEEE High Performance Extreme
    Computing Conference (HPEC) 2022, doi:10.1109/HPEC55821.2022.9926315; arXiv:2211.00720.
11. P. Hübner et al., Apple vs. Oranges: evaluating the Apple silicon M-series SoCs for HPC performance and
    efficiency, arXiv:2502.05317 (2025), <https://arxiv.org/abs/2502.05317>. Author list to verify.
12. Evaluating Apple silicon for data processing, ACM (2026), doi:10.1145/3789237.3809127. Authors and venue to
    add.
13. A controlled study of memory hierarchy transitions in quantum circuit simulation on Apple M4 Pro unified
    memory architecture, arXiv:2605.08792 (2026), <https://arxiv.org/abs/2605.08792>. Authors to add.

*Fortran and GPUs*

14. FTorch: a library for coupling PyTorch models to Fortran, J. Open Source Softw. 10(107), 7602 (2025),
    doi:10.21105/joss.07602. The nearest analogue in form. Authors to add.
15. Exposing Metal acceleration libraries on macOS for Fortran, Fortran Discourse (2023),
    <https://fortran-lang.discourse.group/t/exposing-metal-acceleration-libraries-on-macos-for-fortran/5030>.
    Evidence for C1.
16. LLVM OpenMP support for Apple silicon, llvm-dev mailing list (October 2021),
    <https://lists.llvm.org/pipermail/llvm-dev/2021-October/153357.html>. Offload to Apple GPUs would need Metal.
17. Metal.jl, GPU programming on macOS from Julia, software, <https://github.com/JuliaGPU/Metal.jl>. A route other
    languages have.
18. AMD, Introducing AMD's next-gen Fortran compiler (2025),
    <https://rocm.blogs.amd.com/ecosystems-and-partners/fortran-journey/README.html>. Flang with offload to AMD.

*Performance portability and mini-apps*

19. J. H. Davis et al., Taking GPU programming models to task for performance portability, arXiv:2402.08950;
    ICS 2025. Seven models on five proxy apps, CloverLeaf among them. Authors and venue to verify.
20. P3HPC workshop at SC19, a mini-app programming-model comparison,
    <https://conferences.computer.org/sc19w/2019/pdfs/P3HPC2019-4EEo872AT37XFNn0hNAzRv/28Dv6zrZOx4Ed9bIsN7Le2/6QPaLH6KpgoskTkAyLU1vj.pdf>.
    Title and authors to add.
21. R. Truby et al., BookLeaf: an unstructured hydrodynamics mini-application (2018),
    <https://eprints.whiterose.ac.uk/136556/>. Fortran, with OpenMP and CUDA ports. Details to verify.
22. CloverLeaf hybrid programming models on Cray systems, Cray User Group 2014,
    <https://cug.org/proceedings/cug2014_proceedings/includes/files/pap124-file1.pdf>. Title and authors to add.
23. S. V. Adams et al., LFRic: meeting the challenges of scalability and performance portability in weather and
    climate models, arXiv:1809.07267; J. Parallel Distrib. Comput. (2019). Venue to verify.

*From the proposals: SIMPLE, SINGLE and structural biology*

24. D. Elmlund, H. Elmlund, SIMPLE: software for ab initio reconstruction of heterogeneous single-particles,
    J. Struct. Biol. 180, 420–427 (2012).
25. H. Elmlund, D. Elmlund, S. Bengio, PRIME: probabilistic initial 3D model generation for single-particle
    cryo-electron microscopy, Structure 21, 1299–1306 (2013).
26. C. F. Reboul et al., Rapid near-atomic resolution single-particle 3D reconstruction with SIMPLE,
    J. Struct. Biol. 204, 172–181 (2018).
27. C. F. Reboul, M. Eager, D. Elmlund, H. Elmlund, Single-particle cryo-EM: improved ab initio 3D reconstruction
    with SIMPLE/PRIME, Protein Sci. 27, 51–61 (2018).
28. J. Caesar et al., SIMPLE 3.0. Stream single-particle cryo-EM analysis in real time, J. Struct. Biol. X 4,
    100040 (2020).
29. C. T. S. Van et al., Probabilistic single-particle cryo-EM ab initio 3D reconstruction in SIMPLE,
    Acta Crystallogr. D Struct. Biol. (2025).
30. C. F. Reboul et al., SINGLE: atomic-resolution structure identification of nanocrystals by graphene liquid
    cell EM, Sci. Adv. 7 (2021).
31. B. H. Kim et al., Critical differences in 3D atomic structure of individual ligand-protected nanocrystals in
    solution, Science 368, 60–67 (2020).
32. J. Park et al., 3D structure of individual nanocrystals in solution by electron microscopy, Science 349,
    290–295 (2015).
33. R. Meana-Paneda et al., Time-resolved atomic-resolution Brownian tomography of single nanocrystals reveals
    size-dependent dynamics, Sci. Adv. 11, eady1413 (2025).
34. S. Kang et al., Time-resolved Brownian tomography of single nanocrystals in liquid during oxidative etching,
    Nat. Commun. 16, 1158 (2025).
35. D. Kimanius, B. O. Forsberg, S. H. Scheres, E. Lindahl, Accelerated cryo-EM structure determination with
    parallelisation using GPUs in RELION-2, eLife 5 (2016).
36. A. Morin et al., Collaboration gets the most out of software, eLife 2, e01456 (2013). SBGrid's move to
    Mac OS X.

*To find and add* (not looked up yet)

37. L. J. Kedward et al., The state of Fortran, Comput. Sci. Eng. (2022).
38. M. Norman, miniWeather, a mini-app for atmospheric dynamics, software (ORNL).
39. A. C. Mallinson et al., CloverLeaf: preparing hydrodynamics codes for exascale, Cray User Group (2013).
40. M. P. Allen, D. J. Tildesley, Computer Simulation of Liquids, 2nd ed., Oxford University Press (2017), and
    its example programs.
41. GROMACS's mixed-precision GPU acceleration (Páll et al., J. Chem. Phys., 2020).
42. Single precision in ECMWF's IFS (Váňa et al., 2017; Lang et al., 2021).
43. Mixed-precision solvers in lattice QCD (QUDA) and mixed-precision iterative refinement on GPUs.
44. The OpenACC, OpenMP offload and `do concurrent` (standard parallelism) routes for Fortran on NVIDIA GPUs.

## 12. Release and announcement

Added 2026-12-03 (decisions 13 to 17, ruled the same day). Nothing here is done by an agent: a tag, a release, an archive and every
post are Hans's to make. An agent drafts, checks the text against the repository, and records what came back.

### 12.1 The order

| Stage | What | Needs |
| --- | --- | --- |
| A | The release is ready: P1's items, among them the citation file, the release notes on the commit to tag, the release gate and CI green on it, Zenodo switched on for the repository | Decisions 12 (authors) and 17 |
| B | Hans tags 0.1.0 and makes the GitHub release; Zenodo archives it; the DOI goes into the README, the citation file and the program summary | Stage A |
| C | The MLX team's contacts read the text (decision 15); then one post on Fortran Discourse and one in "Show and tell" on `ml-explore/mlx` | Stage B; decisions 13 and 14 |
| D | With the submission: the preprint on arXiv (decision 11), a short follow-up in the two places of stage C, the Fortran newsletter if it still appears, and Hans's own feeds | P6 |

Stages A to C need none of the paper's measurements and can be done now. Stage D waits for the paper.

### 12.2 What may be said

The advice's statements, each against what the repository holds. The left column is not used as written.

| The advice says | What the repository supports | Say instead |
| --- | --- | --- |
| "Zero-copy GPU acceleration" | The translation of memory order moves no element (the shape is reversed). `mlx_alloc` and `mlx_view` share memory with Fortran where Metal accepts it, and report whether it did; `mlx_from` and `mlx_to` copy; on a CUDA card MLX transfers | No transposition, and memory shared with the host where MLX allows it |
| "Legacy and modern Fortran" | Modern Fortran with GNU Fortran 14 or newer; no legacy code has been ported | Modern Fortran |
| "M2/M5 Ultra vs. RTX PRO 5000" | The archived measurements compare CPU and GPU time on each machine at its own process and thread counts | Report each prototype against its own host baseline |
| "10x–19x speedups" | The `match` row alone (10.6, 13.4, 19.4). The other rows are 3.1 to 6.9, and `insert` is 0.67 and 0.83 on the Macs | Link to the historical study. State that insertion was faster on the Macs' CPUs. |
| A speedup, unqualified | The CPU route is the miniatures' own OpenMP code, not SIMPLE | Name the baseline in the sentence that gives the number |
| NVIDIA beside the Macs | See the [README](../../../README.md#platforms) and [qualification evidence](mlxf_mlx_0325_upgrade.md) | Give the tested card, CUDA versions, binding results and any checks still pending. |
| "TF32 vs. float32 vs. CPU float64" | Measured at `MLX_ENABLE_TF32=0`; float64 runs on the CPU device only | Both facts, as the README has them |
| "Safe ... lifecycle management" | Counted handles, finalizers and defined assignment, and four uses that fail without an error (the README's "Before relying on it") | The mechanism with a link to the limits |
| Molecular and fluid dynamics as results | No code is chosen and nothing is measured | Not in the announcement of 0.1.0; in the paper when P3 and P4 have delivered |
| "Large 3D grids that normally hit VRAM limits" | Not measured (section 5.0, item 3) | In the paper only, once a case study shows it |
| "The gold standard", "will likely draw strong interest" | Opinions | Nothing |

### 12.3 The venues, as read on 2026-12-03

- **MLX.** `ml-explore/mlx` has discussions with a "Show and tell" category. `ml-explore/mlx-c` has none (its
  discussions page does not exist), so one post goes to MLX's, not two.
- **Fortran Discourse** (`fortran-lang.discourse.group`). The thread of 2023 on Metal for Fortran (reference 15)
  is the place's own record of the gap; the post can answer it. The category to post in: to choose at posting.
- **The Fortran newsletter** (`fortran-lang.org/news`). The last issue listed is February 2026, and the page
  names no way to hand in an item. Not counted on; checked again at stage D.
- **CPC's Guide for Authors.** Not read: the publisher's site refused the fetch. Its preprint policy, the
  deposit and the program summary's fields stay P0's item, to be read in a browser.
- **Zenodo.** That only releases made after the repository is switched on are archived, and that Zenodo takes
  its record from `CITATION.cff`, are as remembered: to check when stage A is done.
