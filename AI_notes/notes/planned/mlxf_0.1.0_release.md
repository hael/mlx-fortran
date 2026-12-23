# mlx-fortran 0.1.0 release plan

On 2026-12-23 Hans requested the first release following successful use in SIMPLE.
He named Hans Elmlund as the software author and deferred Zenodo and DOI registration.
Hans published [v0.1.0](https://github.com/hael/mlx-fortran/releases/tag/v0.1.0) at
`799c0d9`. The [compatibility baseline](../../../scripts/public_api_released.txt) records
all 326 public names from that tag. Hans handles the community posts.

## Preparation

- [x] Document the README's four unsafe uses and their alternatives in the
      [quickstart](../../../docs/guides/quickstart.md) and [release notes](../../../docs/release_notes/0.1.0.md).
- [x] Public repository (`github.com/hael/mlx-fortran`).
- [x] Software citation with version and author, validated against the CFF 1.2.0 schema.
- [x] State the GNU Fortran restriction in [installed use](../../../docs/guides/use_installed.md).
- [ ] The quickstart, installed use and API reference read by someone outside the project.
- [ ] A reviewer can install the pinned dependencies and run the examples.

## Release checklist

1. Confirm outside reading and the release date. Include `date-released` in `CITATION.cff` when
   the date is settled. Include that new file in the release commit. The clean gate exports
   only tracked content from HEAD.
2. On that commit run `scripts/release_gate.sh` with the pinned Metal pair. Check both GitHub
   workflows for the same SHA. Record those results with the GitHub release, so updating the
   evidence does not change the commit being qualified.
3. Hans tags that commit `v0.1.0`. On the clean tag run `scripts/release_gate.sh --require-tag`
   and use the [GitHub release text](mlxf_0.1.0_announcement.md#github-release) for publication.
4. On the same source run `python3 scripts/list_public_api.py --freeze`, then `scripts/check_tree.sh`.
   Keep the generated `scripts/public_api_released.txt` in the next commit per the
   [compatibility policy](../../policies/api_compatibility_policy.md). SIMPLE continues to follow
   `main` or a local checkout under roadmap decision 26.

## Verification before the metadata edits

On [`ef1a105`](https://github.com/hael/mlx-fortran/commit/ef1a1050797bf15dabffd5b64cc442ead94c09b9)
the [static workflow](https://github.com/hael/mlx-fortran/actions/runs/51084140977) and
[11 CI jobs](https://github.com/hael/mlx-fortran/actions/runs/51084141127) passed. The three
Metal jobs are build checks. The remaining eight run the CPU-only configurations.

The clean release gate passed in 152 s on macOS 27.3.1, GNU Fortran 16.2.0, CMake 4.5.1,
MLX 0.32.5 and mlx-c `3a68346`. The sandbox could not open Metal. The run outside it opened
one Apple M3 Pro GPU (`applegpu_g15s`). Debug and Release passed 13/13 in 11.97 s and 11.12 s
respectively, with no skips or compiler warnings. Both passed the installed CPU and GPU
consumers and examples. The embedded parent, fetched archive, moving checkout and source
integrity checks passed. CUDA was not rerun. The new FFT energy check remains open there.

The announcement's example matched the installed first program.

## API freeze at v0.1.0

The generated names matched the tagged module and the consumer import list.
With `mlx_from` omitted from the public set in memory, `apicompat` reported exactly
one unannounced removal. The check accepted a documented removal and a new name.

## Community announcements

- [ ] Hans reviews the [two drafts](mlxf_0.1.0_announcement.md#community-posts) against
      the tagged README and release notes.
- [ ] Before the public posts, the MLX team contacts read the drafts and the relevant
      [open questions](apple_questions.md).
- [ ] After the GitHub release, Hans posts once on Fortran Discourse and once in
      “Show and tell” on `ml-explore/mlx`.
- [ ] In the following week record feedback in the history. Route defects to the owning
      plan, feature requests to the roadmap and unclear instructions to the quickstart.

## Checking the claims

Keep the public text within the evidence in the tagged README and release notes.

- Reversing the shape moves no elements. `mlx_alloc` and `mlx_view` can share storage where
  MLX permits it. `mlx_from` and `mlx_to` copy. CUDA may require device transfers.
- Describe modern Fortran with GNU Fortran 14 or newer. Explain counted handles and
  link to the [limits](../../../README.md#before-relying-on-it).
- Use the [platform table](../../../README.md#platforms) and [qualification evidence](mlxf_mlx_0325_upgrade.md)
  for the tested GPU, CUDA versions and any pending checks. State when measurements used
  `MLX_ENABLE_TF32=0`. Use the CPU device for float64.
- The [prototype measurements](../../../docs/algorithms/13_cpu_and_gpu.md) compare each GPU
  to its own host's OpenMP implementation. Matching and insertion gave different results.
  Insertion ran faster on the Macs' CPUs. Avoid a single speedup for SIMPLE, comparisons
  across machines and claims about problem sizes that were never measured.
