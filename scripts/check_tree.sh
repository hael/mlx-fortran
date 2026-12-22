#!/usr/bin/env bash
# scripts/check_tree.sh -- the static gate: every check that needs no compiler, in seconds, so that a broken
# rule stops a build before it starts instead of in review. Lifted from XEMA.
#
#     scripts/check_tree.sh [PYTHON]        (default: the first Python 3.7 or newer on PATH)
#
# Runs, and fails on the first that fails:
#   house/check.py all          the checks shared with SIMPLE and XEMA: file and folder descriptions, guide imports
#                               and skills, OpenMP allocatables, linkage of submodules, import tiers, comments that
#                               cite documents, argument order, the forms not written, only-lists, visibility; the
#                               profile is house_profile.py, the ledger house_ledger.txt (it may only shrink)
#   generate_codeoverview.py    --check: AI_notes/specification/code_base_map.md matches the !@descr: lines and the .inf files
#   check_rules.py              the rules reading can check (layout, size, cbind, libc, reexport,
#                               cbstop, prints, state, arity, ctorcall, ctorexpr, entry, defs, findpkg, mlxpin,
#                               scriptargs, parity, nanmax, cmakeroot, depsroot, fortlsoff, devquery,
#                               devrestore, docex, docsync, cbsig, handle), with ledgers
#                               that may only shrink
#   check_test_registry.py      the suite registry, the testers and the CTest areas agree
#   format_use_blocks.py        the one form of every use block, tree-wide
#   restyle_fortran.py --check  the house layout of every Fortran file under src/ and test/, tree-wide
#   cuda_link_path.py          the indirect library search with a driver or a build-only stub
#   check_cuda_session.sh      the CUDA driver's step selection without a CUDA installation
#   ctest_budget.py --self-test the fast gate's transcript check on complete, failed and truncated runs
#   check_consumer.py           --self-test: the consumer lifetime checker's planted fixtures, each rule's unsafe
#                               form found and its safe form clean; then the consumer programs, which must be clean
#   generate_api_reference.py   --self-test (a changed dummy and a removed public name change the reference, an
#                               unknown name fails it), then --check: docs/reference/api_reference.md is current
# then warns, never fails, about Fortran sources under src/ and test/ that git does not track: the targets
# glob their sources, so such a file builds here and is missing from a commit. It warns the same way about pages
# and scripts under docs, AI_notes, scripts and benchmarks. Run restyle_fortran.py on the files you touched to
# fix what its check reports. scripts/run_fast_gate.sh runs this first.
. "$(dirname "$0")/house/gate.sh"
gate_start "$@"
gate_run scripts/house/check.py all
gate_run scripts/generate_codeoverview.py --check
gate_run scripts/check_rules.py
gate_run scripts/check_test_registry.py .
gate_run scripts/format_use_blocks.py --check
gate_run scripts/restyle_fortran.py --check --tree
gate_run scripts/cuda_link_path.py --self-test
bash scripts/check_cuda_session.sh || exit 1
gate_run scripts/ctest_budget.py --self-test
gate_run scripts/check_consumer.py --self-test
gate_run scripts/check_consumer.py test/consumer/*.f90
gate_run scripts/generate_api_reference.py --self-test
gate_run scripts/generate_api_reference.py --check
gate_untracked src test
gate_end
