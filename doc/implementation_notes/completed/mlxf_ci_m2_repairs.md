# Missing FFTW and M2 fused pose failures

Status: delivered in the working tree, 2026-11-28. Owner request: fix both failures without relaxing tolerances and rerun
the relevant tests. Base: `dff80102a50f16b4c6083fe74c8e90faa741bcd8`; clean `main` at entry.

## Contract and decisions

1. FFTW remains optional and test-only. `polarft_calc` refuses `l_fft` without FFTW with the existing
   `FFTW_MISSING` diagnostic before requesting FFTW buffers. Allocation failures with FFTW present remain
   distinguishable. This repairs workflow decision 6 in `mlxf_cpu_gpu_workflows.md`.
2. The fused cartft route must actually run on the M2 GPU and meet every existing K5 gate. No changed seeds,
   fixtures, frozen tolerances, skipped fused checks, or graph results counted as fused results.
3. Keep the graph route and the checked MLX error contract (design decisions 12, 13, 15, 18 and 19).
   Handle a refused lazy compilation/evaluation where it occurs, with its reason retained. Avoid
   architecture-name special cases; launch geometry and arithmetic belong to the existing workspace/kernel.
4. Diagnose the arithmetic before selecting a repair. The current fused kernel intends the graph's
   per-pixel operation order and compensated accumulation. Compiler contraction/reassociation and the
   reduction's rounding are candidates, not established causes. A change must retain the oracle checks.
5. Validation uses the existing 13 CTest entries, fresh Debug and Release builds with warnings as errors,
   real M2 Metal execution, CPU-only MLX and headless Metal with FFTW absent, and FFTW-present coverage.
   Timings are reported, never correctness gates. No dependency or upstream MLX modification is planned.

## Measured baseline and acceptance

Evidence: `/tmp/mlxf_ci_m2_dff8010_2026-11-28/README.txt` and its linked logs.
With FFTW absent, CPU-only Debug and headless Metal Release each fail the three existing polar refusal
assertions. Both configurations pass all 13 entries with FFTW present.
On the M2 Ultra, the 512-thread fused kernel exceeds its compiled limit of 448. At 256 and 128 threads,
noisy correlation seed 1 still fails rotation (1.561668636e-6 rad against 4.40902832e-7) and shift
(1.254966295e-6 pixels against 1.0692262224e-6). These gates and all other gates are frozen before edits.

### File table

| Owner/file | Intended work |
| --- | --- |
| `src/test/toys/polar/mlxf_toy_polarft_block.f90` | early missing-FFTW refusal |
| `src/test/toys/cartft/mlxf_toy_cartft_workspace*.f90` | launch/error handling and diagnosed arithmetic repair |
| `src/test/toys/cartft/mlxf_toy_cartft_calc*.f90`, `mlxf_toy_cartft_pose_opt_tester.f90` | regression for lazy failure, successful kernel counts and honest fallback |
| `src/test/toys/mlxf_toy_seam_tester.f90`, `src/test/bench/mlxf_bench_cartft.f90` | name source availability accurately; reject benchmark route mismatches |
| `src/test/framework/mlxf_test_defs.f90` | launch default only if needed; no tolerance edits |
| `scripts/toy_mirror.txt` | keep the source inquiry and successful evaluation accounting in the toy ledger |
| `doc/algorithms/` affected page | describe any changed launch/arithmetic behavior |
| this note; `doc/history/2026-11.md`; `doc/implementation_notes/README.md` | decisions, failed experiments, validation, delivery and index |

## Phases and progress

1. Baselines and source ownership checked (done). Existing failing tests are the regression controls.
2. Repair FFTW refusal and diagnose/repair the M2 fused route (done).
3. Format touched Fortran, pass the static gate, run the validation matrix and record results (done).

### Diagnosis and implementation decisions

- The early FFTW availability check passes the existing 90-assertion polar suite without FFTW.
- With 128 threads, adding Metal `#pragma clang fp contract(off)` alone changes the failed noisy correlation
  seed-1 errors to 2.560957324e-7 rad and 1.915903724e-7 pixels; all 303 focused pose assertions pass.
  This isolates contraction as the cause of the remaining small-fixture failures. Keep separate rounding,
  as the graph uses; the CUDA body is unchanged and CUDA results are not claimed.
- Use 256 threads as the default (within the observed M2 resource limit). Larger explicitly requested
  launches remain permitted and a refusal uses the existing graph fallback policy at the actual evaluation.
- Rename `cartft_kernel_builds` to `cartft_kernel_source_available`: construction checks source availability,
  not compilation. Do not add a tiny compilation probe that could still misrepresent a larger launch.
- The forced-refusal regression now supplies invalid source that constructs successfully and fails at lazy
  compilation. Before adding the lazy fallback, it fails both existing fallback assertions (177/179 pass).
  Successful-kernel accounting moves to successful first evaluation, and fused tests assert it is nonzero.
  The strengthened refusal check covers continued graph use and recovery with valid fused source.
- Review found that a later refusal could otherwise leave a positive historical kernel count and a benchmark
  labelled fused. Add `eval_form` through the existing workspace/glue inquiry pattern. Tests require both a
  successful kernel and the fused route; the benchmark rejects a timing whose route differs from its request.
  This is a route-validity check, not a timing threshold. The off-state stub returns zero.

If a candidate does not meet the frozen gates, retain its evidence and continue diagnosis; do not widen
the gates or claim the candidate fixed the failure. A remaining upstream limitation must have a minimal
reproducer and be reported explicitly. Commit/push and remote machine operations are outside this task.


## Validation and evidence

Host: Apple M2 Ultra (`applegpu_g14d`), GNU Fortran 16.2.0, MLX 0.32.4, mlx-c 0.8.0.
All builds use warnings as errors and `FORTLS=OFF`. Metal correctness runs used a real GPU with
`MLX_ENABLE_TF32=0`. The only changed parameter declaration in `mlxf_test_defs` is
`CARTFT_FUSED_TG` (512 to 256); no tolerance, fixture or seed changed.

| Check | Result |
| --- | --- |
| Fresh Debug, Metal, FFTW present; final full fast gate | 13/13 passed, 54.50 s; kernels 6227/6227 |
| Fresh Release, Metal, FFTW present; final full fast gate | 13/13 passed, 28.37 s; kernels 6227/6227 |
| CPU-only MLX, Debug, FFTW absent | 13/13 passed, 26.97 s |
| Metal without GPU access, Release, FFTW absent | 13/13 passed, 4.39 s (expected device skips) |
| Larger cartft fixture, Debug, CPU and GPU | 130/130 passed (before the final route-query assertions) |
| Larger cartft fixture, final Release, GPU | 86/86 passed, including route-query assertions |
| Toys without MLX or FFTW, Debug and Release | built and ran; 135 table lines each |
| Formatting, static gate, compiler warnings | passed; zero warnings in all four library/test configurations |

The two final GPU fast gates contain no device skips and exactly one forced lazy-compilation refusal each
(the regression test). The normal fused routes do not fall back. At the 256-thread default, noisy correlation
seed 1 gives rotation error 2.560957324e-7 radians and shift error 1.915903724e-7 pixels, inside the unchanged
limits 4.40902832e-7 and 1.0692262224e-6. These checks confirm execution, not just kernel-object construction.

Evidence is in `/tmp/mlxf_repair_2026-11-28/`: `debug-final-gate.log`, `release-final-gate.log`,
`cpu-no-fftw-final-ctest.log`, `headless-no-fftw-final-ctest.log`, `release-cartft-n64-gpu.log`,
`debug-cartft-n64.log`, `lazy-refusal-before-fix.log`, build logs, `offstate.log` and its retained builds.
The four configurations' full CTest transcripts are beside their builds (the two FFTW-absent builds remain
under `/tmp/mlxf_ci_m2_dff8010_2026-11-28/`). Baseline and contraction-control evidence remains there too.

The initial Debug gate, concurrent with the larger fixture, passed but reported a 62.50 s budget warning;
this was informational and was not converted into a correctness gate. The final rerun was required by the
subsequent route-query change, not to discard that timing. No canonical throughput claim was remeasured;
the algorithms page distinguishes the original M5 timings from this revised configuration.

Scope limits: no GitHub-hosted job, Linux machine, M5 or CUDA device was run in this task. The CPU-only and
headless configurations reproduce the relevant CI dependency cases locally. No upstream MLX change or
installed-library API change is required. The tests and toys are repaired; commits and remote CI remain
the owner's next integration step.
