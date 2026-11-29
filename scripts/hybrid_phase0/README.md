# Phase 0 of the hybrid batch, one machine's half

These scripts repeat on another Mac what the M5 measured in Phase 0 of the hybrid workflow batch
(`doc/implementation_notes/completed/mlxf_hybrid_workflow_batch_a_report.md`, section 6). They are run by hand; the
gate does not run them.

## Run it

On a quiet machine (nothing else computing, on mains power), after the checkout builds and passes its gate
(`./compile_clean.sh`):

```bash
K=$HOME/hybrid_phase0 NT=8 scripts/hybrid_phase0/run_half.sh
```

`NT` is the threads per part: 8 on the M2 (three parts of eight, `pcg` as one process of 24), 10 on the M5. `K` is a
directory outside the repository; it receives the sources, the builds, the records and the result.

## What it does

1. `build_exes.sh` exports two pinned commits into `K` and builds three Release executables with warnings as
   errors: the base, the instrumented one, and the base with the padded cube's two FFTW plans measured
   (`fftw_measure.patch`). It also compiles the FFTW probe `fftw_plan_bench.f90`. The checkout is not touched.
2. `step2.sh`: the baseline of `pcg` and `reproject` at `small` and `bench`, both routes, with the base executable.
3. `step3_fftw.sh` and `step3_workflows.sh`: estimated against measured plans, against FFTW alone and in the CPU
   passes.
4. `step4_ab.sh` and `step4_parts.sh`: base, instrumented and measured-plan executables interleaved, then the parts'
   profile (`profile=parts`).
5. `tables.sh` writes `K/PHASE0_TABLES.txt`: the machine, the tables of every step, and the machine's state before
   and after each timed step.

## What comes back

`K/PHASE0_TABLES.txt`, one text file. The records it was made from stay in `K/records`.

## If a build does not find its libraries

mlx-c is found as the library's own build finds it (`MLXC_ROOT`, the checkout's `.deps/install`, Homebrew). The
probe takes FFTW from Homebrew; elsewhere set `FFTW_LIBDIR`, and `FFTW_THREADS=fftw3f_omp` where FFTW's threads
library is the OpenMP one.
