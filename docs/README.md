# mlx-fortran documentation

These pages are for people who use mlx-fortran, review how it works, or start to contribute. The
[README](../README.md) at the top of the repository is the place to start: what the library is, how to install
it, and a first program.

- **[Guides](guides/quickstart.md)** — the [quickstart](guides/quickstart.md) for a Fortran programmer, the
  [installed package](guides/use_installed.md), [timing lazy computations](guides/time.md),
  [running the workflows](guides/run_workflows.md) on your machine,
  [using it from SIMPLE](guides/use_from_simple.md), [replacing BLAS](guides/replace_blas.md), and the
  [development setup](guides/set_up_dev.md).
- **[How mlx-fortran works](algorithms/README.md)** — the method for reviewers: how the binding maps Fortran onto
  MLX, and the GPU implementations built with it, with their measured speed and accuracy.
- **Reference** — the [binding contract](reference/binding_contract.md), the library's promise to the programs
  written against it; every public name [by area](reference/api_by_area.md) and in the generated
  [API reference](reference/api_reference.md).
- **[Release notes](release_notes/0.1.0.md)**.

The maintainers' record, the plans, policies and history behind these pages, is in the `AI_notes` folder.
