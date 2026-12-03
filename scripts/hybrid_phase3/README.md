# Phase 3 of the hybrid batch, one machine's half

These scripts repeat on another machine (a Mac, or a Linux host with an NVIDIA card) what the M5 measured in Phase 3
of the hybrid workflow batch
(`doc/implementation_notes/completed/mlxf_hybrid_workflow_batch_b_report.md`): the connected CPU/GPU chain and the
standalone workflows' FFTW planning. They are run by hand; the gate does not run them.

## Run it

On a quiet machine (nothing else computing, on mains power), from a checkout whose HEAD holds the chain (the commit
of Part B), after it builds and passes its gate (`./compile_clean.sh`):

```bash
scripts/hybrid_phase3/run_half.sh out=$HOME/hybrid_phase3 nthr=8
```

`nthr` is the threads per part: 10 on the M5, 8 on the M2 (three parts of eight; the chain and `pcg` as one process
of 24) and 8 on a Linux host with hyperthreads, where the parts are named too (`nthr=8 nparts=6` on the Blackwell
host: six parts of eight, the chain and `pcg` as one process of 48); `nparts` (default 3) is the number of parts; `one` (default 8) is the chain's second process size, the
allocation both machines share. `out` is a directory outside the repository; it receives the sources, the builds,
the records and the result. Every script of the directory takes these same arguments, so a step can be run again
alone.

## What it does

1. `build_exes.sh` exports two commits into `out` and builds two Release executables with warnings as errors: the
   base (`871e045`, before the chain) and the final one (the checkout's HEAD). It runs the final executable's
   `hybrid_cycle` checks and the chain's agreement mode at `small` before anything is timed. The checkout is not
   touched.
2. `step_plans.sh`: `pcg`, `reproject` and `pose` at `bench`, both routes, in two brackets a workflow: base, final
   (`plan=estimate`), base; then final under `plan=estimate`, `plan=measure`, `plan=estimate`.
3. `step_chain.sh`: the chain (`suite=hybrid`) at `bench` and `small`, CPU and hybrid, `pcg_iters=2` and `5`, as one
   process of nparts x nthr threads and of `one`.
4. `step_parts.sh`: the chain's parts' phase (`phase=parts`), nparts processes of nthr threads, at `bench` and
   `small`.
5. `step_profile.sh`: the chain at `bench` as one process of nparts x nthr threads, both modes, with
   `profile=parts`: the stages of the pass and the parts inside the PCG's assembly (`end_accum`) and the reference
   preparation.
6. `tables.sh` writes `PHASE3_TABLES.txt` in `out`: the machine, the executables, every summary the launcher wrote,
   the parts profile with the ceiling each of the two operations gives the connected pass (the pass over the pass
   less the whole operation), and the machine's state before and after each timed step (Phase 0's `timed.sh`: on
   macOS the thermal state, on Linux the card's temperature, utilization and memory).

Times never pass or fail; every invocation is kept. A comparison of two executables or two plans is read inside its
bracket: when the bracket's two base invocations differ by more than 5 %, it judges nothing.

## What comes back

`PHASE3_TABLES.txt` in `out`, one text file. The records it was made from stay in `out/records`.

## If a build does not find its libraries

The scripts read no environment variable of their own. mlx-c is found as the library's own build finds it; the
checkout's `.deps/install` (or, on a host with a card, `.deps/install-cuda`), when there is one, is named to CMake.
