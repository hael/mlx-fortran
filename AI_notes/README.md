# The record

This folder is the record the agents keep for each other and for the maintainer: the rules the work follows, the
code as built, one note per piece of work, the history, and how work is done here. It is written to be looked up by
someone who knows the code. The pages for people, those who use mlx-fortran, review its method or start to
contribute, are in [`docs/`](../docs/README.md); the [README](../README.md) is the front page.
`scripts/house/documentation_policy.md`, shared with SIMPLE and XEMA, says which reader each area serves and how each
is written; the checks `doc_layout` and `human_docs` hold it.

| Folder | Holds |
| --- | --- |
| [policies/](policies/README.md) | the contracts the code keeps beside the binding contract (which is a page for users, [`docs/reference/binding_contract.md`](../docs/reference/binding_contract.md)): backend consistency, API compatibility, compile time, tests, toy examples |
| [specification/](specification/) | the code as built: [the register](specification/architecture_principles.md) of the rules taken from SIMPLE and XEMA, the generated [code map](specification/code_base_map.md), and in `compiler_issues/` the reproducers of the compiler defects the library works around |
| [notes/](notes/README.md) | one note per piece of work, in `planned/`, `completed/` or `rejected/`: the plans, their reports, the [roadmap](notes/planned/mlxf_roadmap.md), the [questions for the MLX team](notes/planned/apple_questions.md) |
| [guides/](guides/how2write_agent_plans.md) | how a plan for an agent is written (SIMPLE's guide) |
| [history/](history/) | one file per month: owner decisions, delivered batches, negative results, overrides; newest entry first |

The code map is generated (`scripts/generate_codeoverview.py`) and the API reference in `docs/reference/`
(`scripts/generate_api_reference.py`); the static gate fails when either is stale.
