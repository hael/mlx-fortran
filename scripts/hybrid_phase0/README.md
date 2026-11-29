# Phase 0 of the hybrid batch, one machine's half

These scripts repeat on another Mac what the M5 measured in Phase 0 of the hybrid workflow batch
(`doc/implementation_notes/completed/mlxf_hybrid_workflow_batch_a_report.md`, section 6). They are run by hand; the
gate does not run them.

## Run it

On a quiet machine (nothing else computing, on mains power), after the checkout builds and passes its gate
(`./compile_clean.sh`):

```bash
scripts/hybrid_phase0/run_half.sh out=$HOME/hybrid_phase0 nthr=8
```

`nthr` is the threads per part: 8 on the M2 (three parts of eight, `pcg` as one process of 24), 10 on the M5; `nparts`
(default 3) is the number of parts. `out` is a directory outside the repository; it receives the sources, the
builds, the records and the result. Every script of the directory takes these same arguments, so a step can be
run again alone.

## What it does

1. `build_exes.sh` exports two pinned commits into `out` and builds three Release executables with warnings as
   errors: the base, the instrumented one, and the base with the padded cube's two FFTW plans measured
   (`fftw_measure.patch`). It also compiles the FFTW probe `fftw_plan_bench.f90`. The checkout is not touched.
2. `step2.sh`: the baseline of `pcg` and `reproject` at `small` and `bench`, both routes, with the base executable.
3. `step3_fftw.sh` and `step3_workflows.sh`: estimated against measured plans, against FFTW alone and in the CPU
   passes.
4. `step4_ab.sh` and `step4_parts.sh`: base, instrumented and measured-plan executables interleaved, then the parts'
   profile (`profile=parts`).
5. `tables.sh` writes `PHASE0_TABLES.txt` in `out`: the machine, the tables of every step, and the machine's state before
   and after each timed step.

## What comes back

`PHASE0_TABLES.txt` in `out`, one text file. The records it was made from stay in `out/records`.

## If a build does not find its libraries

The scripts read no environment variable of their own. mlx-c is found as the library's own build finds it; the
checkout's `.deps/install`, when there is one, is named to CMake. The probe links the FFTW libraries that the base
build's configuration reports, so it needs nothing the build did not already find.
