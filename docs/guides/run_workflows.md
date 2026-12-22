# How to compare the CPU and the GPU on your machine

`scripts/run_workflow.sh` runs the workflows of the SIMPLE miniatures as SIMPLE runs them, `nparts` processes of
`nthr` threads, once on the CPU route and once with the GPU shared by the same processes.
[The CPU and the GPU, side by side](../algorithms/13_cpu_and_gpu.md) says what is compared and what the
measurements mean; the records of the machines measured so far are in [`benchmarks/`](../../benchmarks/).

For published settings the script checks the pinned pair recorded beside the build in
`mlxf_dependencies.txt` and the installation's `mlxf_deps.txt`. Leave `MLXC_ROOT` unset or point it
to that same installation. Use `size=small` for local checks with other builds. Each workflow record
includes the backend, resolved paths, attention argument count, dependency identity and pin result.

```bash
brew install fftw                          # FFTW in single precision, for the CPU route (test executable only)
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=ON -DFORTLS=OFF
cmake --build build -j && cmake --install build
scripts/run_workflow.sh all nparts=3 nthr=10 size=bench   # the M5 Ultra's sizes (box 160)
scripts/run_workflow.sh all nparts=2 nthr=4 size=small    # box 64, for a 16 GB Mac
```

The workflows are `match`, `reproject`, `pose`, `pcg`, the polar continuous solves `shift`, `joint` and `view`,
the connected chain `hybrid`, or `all`. The table lands in
`workflow_runs/BENCH/WORKFLOW_SUMMARY.md` (and `.tsv`), with every part's record beside it in SIMPLE's report layout.
Each mode runs twice, interleaved; the table gives their spread and marks one beyond 2.3 %, and flags a weak
baseline (a CPU stage that ten threads do not make six times faster, or one slower per thread than a recorded
reference). The scripts start immediately and record the machine's load; its state is yours to control. `match`
also runs at twelve 2D sizes, a bank of 100 to 500 classes (`size=88l100` to `size=128h500`), with `form=` choosing
how a row is filled (`dense`, `prefix`, `pairs`, `greedy`, `shc`; `keep=` the share in percent):

```bash
scripts/run_workflow.sh match nparts=3 nthr=10 size=88h200 form=pairs keep=10
```

`match` at `size=bench` and the chain `hybrid` take `refine=`:
- `none`, the default, fills the table alone;
- `map` goes on to SIMPLE's shift refinement (the pool of shift maps, the searches in their cells, the refined
  entries) on 480 particles, with the maps and searches on the host in both modes;
- `map_rows` (`match`, `mode=gpu` only) makes the screen on the GPU as rows of shifted particles, the searches on
  the host;
- `joint_rows` (`match`, `mode=gpu` only) makes that screen and, for particles on the window, the searches on the
  GPU as patches of shifted references; particles on the disk keep the host's searches.

Under a map path `match` also takes `screen=window|disk`: every particle on the window (the default), or a first
centring, with 96 particles each screened on the disk under the map's prior.

On the CPU route the cell's refinement reads the stored shift's best over the rotations from the row's fill, as
SIMPLE does; the GPU's fill keeps no minima and scans the rotations at the stored shift. The key appears in the
runs' names (`_refinemap`) and in the table.

```bash
scripts/run_workflow.sh match nparts=3 nthr=10 size=bench refine=map
scripts/run_workflow.sh match nparts=3 nthr=10 size=bench mode=gpu refine=joint_rows
scripts/run_workflow.sh match nparts=3 nthr=10 size=bench mode=gpu refine=map_rows screen=disk
```

`scripts/polar_kernel_session.sh` gathers, from one command after `./compile_clean.sh`, what decides and tunes the
two GPU kernels of the polar continuous solve on another machine: the gate's transcript, the solve's bench on one
process, the two kernels' verdict (graph form over fused form at both settings), the shift, joint and view workflows'
table at `nparts x nthr` (`table_one=yes` adds one process), and a sweep of their tiles (one scratch build, the test
executable rebuilt a tile). It waits for a quiet machine before each timed step, marks loaded ones, resumes when given
the same `out=`, and writes `REPORT.md` and a `.tar.gz` to carry home. It takes hours (an estimated three and a
half on the M5 Ultra):

```bash
nohup scripts/polar_kernel_session.sh nparts=3 nthr=8 out=$HOME/mlxf_evidence/polar_kernels_m2 > /dev/null 2>&1 &
```
