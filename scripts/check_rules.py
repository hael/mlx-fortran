#!/usr/bin/env python3
"""The rules of CLAUDE.md, the skills and doc/architecture_principles.md that a compiler does not check,
over src/, test/ and the CMake files. Adapted from XEMA's scripts/check_rules.py.

    scripts/check_rules.py            report every finding, exit 1 if any
    scripts/check_rules.py --list     also print each rule with the ledger it allows

A LEDGER names the files that do not follow a rule yet, with their count and the reason; a ledger may only
shrink: a file not in it, or a count above its entry, fails, and so does a count BELOW its entry (lower the
entry in the same change, so the ratchet holds what was gained).

Rules:
  layout     no `block` construct; no `goto`; no `!>` comment; no `interface operator`/`interface
             assignment` block (operators are type-bound generics); `if( cond )then`, a blank inside each
             parenthesis of an `if`'s condition (the skill's layout); a contains inside a procedure (not one of a
             derived type) has a blank line on each side; a THROW_HARD/THROW_WARN call on one
             physical line; no typed character constructor of non-literal elements passed straight as an
             argument (gfortran 15 corrupts the heap; assign it to a local first)
  inf        every directory holding Fortran has a non-empty <dir>.inf
  size       a library module or submodule file (src/core, src/defs; a tester excepted) has at most MAX_LINES
             lines; SIZE_LEDGER names the files above it, with their count and the reason (a ratchet: lower the
             entry as the file shrinks, delete it below the limit)
  publist    a public :: statement continued over several lines is packed: no physical line of it but its
             last holds a single name (names fill a line to the 120-column limit; a comment line naming the
             group that follows may stand inside the continuation). PUBLIST_LEDGER names the files not
             packed yet, with their count of single-name lines
  surface    every library module (src/core) restricts its interface: one `public ::` block and a bare
             `private`, and no `public` attribute on a declaration (installed .mod files make every public
             name API)
  cbind      `bind(c, name='mlx_...')` only in the generated layer (build/gen, never in src/)
  libc       a binding to the C library (LIBC_NAMES: strlen, memcpy, ..., rename, lstat, ...) only in
             src/core/runtime/mlxf_libc.f90
  reexport   no module under src/core uses mlxf, the user module (test code may); mlxf.f90 re-exports no
             mlxc_ name of the generated layer
  cbstop     a procedure C++ calls (a bind(c) procedure with a body) never stops: no stop, error stop or
             THROW_* inside it
  prints     library code does not print: no write(*,...), print, or write to output_unit/error_unit in
             src/core outside the error module, and no variable given output_unit or error_unit (a write
             through it prints too); testers, *_tester.f90, are test code and may
  state      no module-level variable outside the ledger: module-scope declarations are constants or
             nothing (doc/architecture_principles.md, section 2, lists the allowed state)
  arity      no procedure has more than five dummy arguments; one that needs more takes a spec type.
             Exempt: every bind(c) procedure and interface (the generated layer's, and callbacks whose
             signature C fixes; a bind(c) procedure written for any other reason is a review finding), and a
             procedure of a toy module (mlxf_toy_*) that the mirror ledger lists as mirrored (a binding's
             implementation or a public module procedure): it keeps
             SIMPLE's dummy list, as a bind(c) procedure keeps C's, and so does its twin <name>_mlx, the glue
             procedure its guarded call hands the same list to. An addition obeys the rule
  ctorcall   no array constructor holds a reference to a library function by name: the mlx_* and mlxf_*
             names of src/core/mlxf.f90's public statements (the generics that keep an intrinsic's name,
             real, max, sum, ..., are left to ctorexpr, as plain Fortran uses them in constructors too):
             gfortran never finalizes such a result, so a handle in it leaks
             (doc/compiler_issues/gfortran_finalize_ctor_function_results.f90)
  ctorexpr   an element of an array constructor that refers to a handle is a bare designator (a, v(i),
             w%r, w%r(i)): an operator result or a generic's result there ([a*2.0, b], [-a, b], [(a), b],
             [exp(a), b]) is never finalized either. The handles of a file are the names and components it
             declares type(mlx_array) or class(mlx_array), anywhere in it; the getters a%shape(), %ndim(),
             %size(), %kind(), a keyword name and the argument of an inquiry intrinsic (size, lbound, ubound,
             shape, rank, allocated, present, storage_size, ...) are not references; an implied-do is checked
             through its items; a call of a function the file defines or declares with a handle result, or
             imports by name from a file of the tree that defines it (a generic that holds one included; the
             user API's names are ctorcall's), counts as a reference (it is never bare)
  entry      every procedure that implements a name of the user API (the public block of src/core/mlxf.f90:
             its procedures, the specifics of its generics, the bindings of its types except final) opens with
             an entry call (mlxf_enter, mlxf_guard_thread, mlxf_require_device) or a call to a guarded helper
             (ENTRY_HELPERS), whose own first statement is checked the same way: the one-thread guard and the
             initialisation run on every path, empty inputs included. The lifetime bindings (ENTRY_IF_LIVE) may
             open with the guard conditional on a live handle instead. ENTRY_EXEMPT names the exceptions
  defs       exported = defs, local = stay (SIMPLE's and XEMA's rule): a named constant (a parameter, a
             vocabulary constant included) or a behaviourless derived type (no type-bound procedure, no
             private component) that another module imports is declared in src/defs, unless DEFS_EXCEPTIONS
             claims it with a reason; one used only inside its module stays there; a class (type-bound
             procedures or private components) stays with its module. Test code shares its constants and
             records through src/test/framework/mlxf_test_defs.f90, a defs module of the same form. A defs
             module holds constants and behaviourless types only (no contains), imports only the generated
             layer and the intrinsic modules, writes no public statement or
             attribute and no bare private (public by default, as XEMA's defs modules), and lists every name
             it imports in a `private ::` statement, so that an installed .mod re-exports nothing it imports
  handle     every type that holds an MLX handle (HANDLE_TYPES) is defined once under src/core, with a `final`
             procedure and a defined assignment (`generic :: assignment(=)`): intrinsic assignment would copy
             the handle without counting it, and a handle no finalizer releases leaks
  findpkg    no `find_package(... REQUIRED ...)` in the CMake files (CMakeLists.txt, cmake/*.cmake): a missing
             dependency is tested by its _FOUND variable and fails with a FATAL_ERROR that says what was
             searched and how to install it (SIMPLE's and XEMA's policy), never with CMake's own message
  mlxpin     the pair of MLX and mlx-c the configure builds for a checkout that holds none is pinned in
             CMakeLists.txt (MLXF_MLX_PINNED_VERSION, MLXF_MLXC_PINNED_VERSION, each with the SHA-256 of
             GitHub's archive of its tag, 64 hexadecimal digits), and the other places that name the pair name
             the same tags: the defaults of scripts/build_mlx_deps.sh (MLX_TAG, MLXC_TAG, which mlx_ref= and
             mlxc_ref= replace) and the CI's of the same names (.github/workflows/ci.yml), so that a build by
             hand, the CI's and the configure's are one pair; and the script names its recipe in one line
             RECIPE=<number>, which the configure compares with the record of a checkout's own prefix; and
             every file under scripts/patches is a patch of the pinned MLX, mlx-<pinned tag>-<name>.patch,
             since the script applies the pinned tag's patches and no others: one left from an earlier pin
             would be dropped without a word
  apicompat  a public name of the last release stays public or is announced: scripts/public_api_released.txt,
             written by scripts/list_public_api.py --freeze when a release is tagged (absent before the first),
             lists the released names, and each one the public block of src/core/mlxf.f90 no longer has stands
             under the heading "Removed or changed" of doc/release_notes/<version>.md, the version of
             CMakeLists.txt's project() (doc/policies/api_compatibility_policy.md). A self-test plants a
             released name the block lacks on every run, and fails the rule when it is not found
  upstream   .github/workflows/upstream.yml, the job against the next pair of MLX and mlx-c, keeps its shape: it
             runs on a schedule and on workflow_dispatch and never on push, pull_request or pull_request_target
             (ci.yml's), it runs scripts/ci_cpu_job.sh and scripts/ci_linux_job.sh, ci.yml's job scripts, and it
             writes no version (x.y.z): the pair is upstream's of the day and the pin is CMakeLists.txt's. A
             self-test plants a push: trigger in the file on every run, and fails the rule when it is not found
  scriptargs a script's settings are its arguments: no shell script of the checkout's root or under scripts/
             reads an environment variable of its own. The first use of every capital name in it is a plain
             assignment (a name set by for, local or read, or by a script of the tree it sources, is its own;
             a use inside a function counts from the function's call, so a name the script assigns anywhere
             is its own there; a here-document with a quoted delimiter is another language's text), no name
             is assigned from its own default (NAME="${NAME:-default}" takes the caller's) and none is
             expanded with an empty default (${NAME:-}, the form for a name that may be unset), except the
             variables of others that SCRIPT_ARGUMENTS lists for the script, each with its owner; a listed
             name the script no longer reads fails too (the list only shrinks). A setting that was a
             variable before is refused when a caller still sets it (scripts/mlxf_former_settings.sh), by
             name, without an expansion
  parity     scripts/mlxc_parity.txt, the parity ledger, names every mlx-c function once: the same names as the
             headers (MLXC_ROOT, then the configure's search: the prefixes under .deps, Homebrew's and the
             system's, each only with its include/mlx/c; or the build's prototype list when no header is
             found), with backport lines optional in the headers. Each name has a known class. PARITY_MLXC_VERSION
             is the minimum: older headers fail, a newer release's added or removed names are printed as warnings.
             A public line's Fortran name is in the public block of mlxf.f90
             (for T%b, the type T is); a line is public or plumbing exactly when the library (src/core,
             src/defs, testers aside) calls the function; a pending line names a phase of the parity plan
             that its Progress has not closed; and the count of pending lines equals PARITY_PENDING (a ratchet:
             lower it in the same change)
  mirror     scripts/toy_mirror.txt, the mirror ledger (doc/policies/toy_example_policy.md), has one line per
             public type, per public type-bound procedure and per public module procedure of every toy module (a
             module mlxf_toy_<stem> under src/test/toys): the toy's module and name (T, T%binding or the procedure),
             then SIMPLE's module and name, or `addition` and a reason (a tester's entries, *_tester, are the
             registry's, not the toy's, and need no line). A type, binding or procedure without a line fails; so
             does a line that names
             nothing the code has, a name listed twice, a mirrored line whose toy name differs from SIMPLE's or
             whose module is not mlxf_toy_<stem> beside simple_<stem> (mlxf_toy_<stem>_mlx stands beside
             simple_<stem> too when the seam ledger classes that module as device, and only then: the device
             half of a miniature whose host half keeps the stem), an addition without a reason, and a
             ledger whose header does not record the SIMPLE commit that was read
  seam       scripts/toy_seam.txt, the seam ledger (doc/policies/toy_example_policy.md), has one line per
             mlxf_toy_* file of src/test/toys that is not a tester: its stem and its class, host, glue, device or
             pending. A file without a line fails, and so does a line without a file or with another class. A
             host file imports no MLX name (mlxf, a generated mlxf_c_* module or a module the ledger classes as
             device) and does not name USE_MLX: it compiles without the library. A glue file is a submodule named
             <unit>_mlx with one #ifdef USE_MLX and its #else: an import of an MLX name stands inside that branch,
             nowhere else, and a second #ifdef fails. A device file imports no host module of a toy class
             (mlxf_toy_device_work, the opaque type the workspaces extend, excepted; and a device module
             <stem>_mlx may import <stem>, its own host half, whose records it fills). The count of pending
             lines equals SEAM_PENDING (a ratchet: lower it in the same change)
  nanmax     test code (src/test, test/, *_tester.f90) reduces with nan_maxval (src/test/framework/mlxf_test_reduce.f90),
             never maxval(abs(...)): maxval may skip a NaN among finite values, so an error reduced with it
             passes a corrupt element. A reduction along a dimension (dim=) builds a reference array and is
             left alone. The scalar accumulation `x = max(x, abs(...))` (an assignment whose right side opens
             with max( and holds an abs() fails the same way: max(acc, NaN) may keep acc. It is written
             nan_max(x, abs(...)) (two operands) or nan_maxval([...]); NANMAX_LEDGER names the testers of
             src/core that still accumulate with max
  cmakeroot  the CMake files name the library's own directories (PROJECT_SOURCE_DIR, PROJECT_BINARY_DIR,
             CMAKE_CURRENT_*), never CMAKE_SOURCE_DIR or CMAKE_BINARY_DIR, which name a parent project's when
             mlx-fortran is added with add_subdirectory()
  depsroot   the dependency directory is one setting: where the build keeps its own MLX and mlx-c, their
             archives, scratch and logs is MLXF_DEPS_ROOT in the CMake files and deps= in
             scripts/build_mlx_deps.sh, each with the checkout's .deps as its default in one line (the set() of
             CMakeLists.txt, the DEPS= of the script), and no other line of them builds a path into .deps from
             a variable (${PROJECT_SOURCE_DIR}/.deps, $ROOT/.deps): a build that fetched the library as an
             archive names a directory that outlives the extracted source, and a path written beside the
             setting would put MLX back inside it. A self-test plants such a path on every run, and fails the
             rule when it is not found
  fortlsoff  no editor side effects downstream: every configure line (cmake -S, cmake -B, cmake ..; a line
             continued with a backslash read whole) of scripts/release_gate.sh, scripts/check_install.sh,
             scripts/ci_*.sh, .github/workflows/ci.yml, README.md, doc/quickstart.md and
             doc/how2s/how2use_from_simple.md names -DFORTLS=OFF or configures no producer (a consumer of the
             installed package, -Dmlxf_DIR= or a consumer/ source, or the release gate's mlx-c probe), and every
             line of theirs that gives a compile script CMake options (compile_clean.sh, compile_debug.sh or
             recompile.sh with a -D) names -DFORTLS=OFF. The developer's compile scripts are outside the rule
  devquery   test code (src/test/, *_tester.f90, test/*.f90) asks whether a GPU is present only through
             mlxf_test_utils (test_devices, gpu_present, gpu_check_runs, metal_check_runs), which tells the
             sessions apart (Metal or CUDA with a GPU, either without one, a CPU-only MLX) and so asks both
             backends, mlx_metal_is_available and mlx_cuda_is_available: a call of mlx_device_count(MLX_DEVICES%gpu)
             elsewhere is in DEVQUERY_LEDGER or fails. Nor does test code outside mlxf_test_utils ask
             mlx_metal_is_available whether a GPU runs (on CUDA it is false with a GPU there, and the check skips):
             a call of it elsewhere is in METALQUERY_LEDGER or fails; a self-test plants one on every run. The
             outside programs of test/consumer/, which cannot use the test library, classify for themselves: a
             file that asks for the GPU count also calls both backend queries, else a CUDA build without a GPU
             looks like a CPU-only MLX
  devrestore a procedure of the test code the suites run (src/test/ and *_tester.f90 under src/; aside: the
             benchmarks of src/test/bench/, each a process of its own, and the guard members, guard_*, each a
             child that stops at its guard) that selects a device hands back the one it found: it saves it
             first (<name> = mlx_default_device()) and, read from top to bottom, never returns or ends with its
             own selection standing (call mlx_set_default_device(<name>) comes first). The suites of an area
             run in one process, so the device one leaves is the next one's default, and a check that needs
             the GPU then meets the CPU when the CPU alone was asked for. DEVRESTORE_LEDGER names the files
             with a procedure that keeps its selection, with their count and the reason; a self-test plants a
             loop that keeps its last device and a return before the restore on every run, and fails the rule
             when either is not found
  docex      the documents' Fortran is run: every fenced fortran block of README.md, doc/quickstart.md,
             CONTRIBUTING.md and doc/how2s/how2time.md is preceded by <!-- example: test/consumer/<file> --> and is a verbatim run of that
             file's lines (scripts/check_install.sh compiles and runs those programs against the installed
             package); every row | D<n> | of the quickstart's table has exactly one block ! D<n> in
             test/consumer/mlxf_example_differences.f90 or names a member of the registry's GUARDS, and every
             block ! D<n> has its row
  cbsig      the procedures C++ calls keep C's passing modes: each dummy of the four callbacks of CALLBACKS is
             declared with or without value as C passes it (a dummy the procedure ignores, which no test can
             observe, included)
  fftw       FFTW is test code's, behind one module: a name of FFTW's single-precision API (fftwf_...) and a
             bind(c) to FFTW (name='fftw...') stand only in FFTW_HOME (src/test/framework/mlxf_test_fftw.f90); no file
             under src/core or src/defs names MLXF_HAVE_FFTW; the library's CMake and package files (CMakeLists.txt,
             src/CMakeLists.txt, cmake/*; comments aside) never name FFTW: it is linked to mlxf_test_exec only
  humandocs  the pages of HUMANDOC_DIRS (doc/algorithms/) are written for people and carry none of the record's
             labels outside fenced code: no section sign, no path into doc/implementation_notes/ or
             doc/history/, no date, no plan or run name (the basenames of doc/implementation_notes/, a report's
             without _report), no deliverable or ruling code (K5, R1), no "Phase <n>", "decision <n>",
             "ruling", "roadmap rank", "question <n>", no benchmark case label (2500_4), no TODO/FIXME/XXX;
             every relative link resolves (XEMA's check_human_docs.py)
  kcontract  a kernel's two sources round alike: in a file whose Metal source turns contraction off
             (#pragma clang fp contract(off)), the CUDA source is built from named constants of that file
             (%cuda_source = A//B//C), and in them no plain multiply stands beside an add or a subtract in one
             expression: NVRTC fuses such a multiply into the add (its default, and MLX passes no option
             against it), so it is written __fmul_rn(a, b), which is never merged. Read per statement and per
             parenthesis, the contents of [...] and integer declarations (uint, int) aside
  ownrandom  no Fortran file under src/ or test/ names the intrinsic generator (random_number, random_seed,
             random_init): its sequence is the runtime library's, and a program does not always load the
             compiler's own, so a seeded fixture would be other data there and its frozen tolerances would judge
             what they were never calibrated on. Test code draws with seeded_random after set_fixed_seed
             (src/test/framework/mlxf_test_random.f90), whose sequence its tester holds to known numbers
  apiex      an example of the reference (scripts/generate_api_reference.py) is a region of a tester from a line
             `!@example <name>` to the next `!@endexample`: the markers pair (no region left open, no end
             without a start, no start inside a region), the name is a public name of mlxf, the region holds no
             assertion (assert_*) and no name the file imports from the test library (mlxf_test_*), and the
             file is a tester the test registry runs. EXAMPLE_FLOOR names the public names that keep an example
             (it may only grow). A self-test plants a region left open, one naming a name that is not public and
             one holding an assertion on every run, and fails the rule when one is not found
  errclass   every call of mlxf_report in the library names the class of its failure as its third argument,
             a member of MLX_ERROR_CLASSES other than none (MLX_ERROR_CLASSES%argument, ...), so that
             mlx_last_error_class() describes every error the library finds itself. A self-test plants a call
             that names none on every run, and fails the rule when it is not found
  xfail      the failures a CUDA session expects (CUDA_EXPECTED of mlxf_test_defs, which the test library
             counts apart on a CUDA build) may only shrink: every line is written
             expected_failure('<suite>', '<message>', <question>), is in XFAIL_LEDGER with the same question,
             names a versioned exception in doc/policies/test_environment_policy.md awaiting local validation, and has
             its message in a tester; an entry of XFAIL_LEDGER no line has is deleted. CUDA_EXPECTED is named
             by mlxf_test_defs and mlxf_test_utils alone

Python 3.7 or newer, standard library only; it runs before the compile.
"""
import os
import re
import sys

# no bytecode cache beside the sources: the release gate holds the source tree unchanged by a build
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
# the lifetime analysis the installed consumer checker shares (scripts/mlxf_consumer_checks.py): one implementation
from mlxf_consumer_checks import (HANDLE_TYPES, HANDLE_DECL, PROC_HEAD, code_of, logical_lines,  # noqa: E402
                                  statements, constructors, split_top, matching, handle_names, handle_functions,
                                  imported_names, ctorcall_findings, ctorexpr_findings)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOPS = ('src', 'test')
CORE = 'src/core/'
DEFS = 'src/defs/'
# the defs module of test code: the constants several test modules share, under the same form
TEST_DEFS = 'src/test/framework/mlxf_test_defs.f90'

CBIND_LEDGER = {}
# testers of the library that still accumulate an error with scalar max (rule nanmax); may only shrink
NANMAX_LEDGER = {}
LIBC_LEDGER = {}
PRINT_ALLOWED = ('src/core/runtime/mlxf_error.f90',)
PRINT_LEDGER = {
    'src/core/io/mlxf_print.f90': (1, 'mlx_print writes an array\'s text to the unit the caller gives, the standard output by default'),
}
# the process-global state the register allows: the handle registry, the last error and the initialisation
# flag of the library, and the assertion totals of the test library
STATE_LEDGER = {
    'src/core/runtime/mlxf_device.f90': (1, 'the initialisation flag: error handler installed, and whether MLX can allocate'),
    'src/core/runtime/mlxf_error.f90': (1, 'the last error: MLX reports it through a C callback, read by mlx_last_error'),
    'src/core/runtime/mlxf_registry.f90': (1, 'the handle registry: one table of the live MLX objects, serials and counts'),
    'src/test/framework/mlxf_test_random.f90': (2, 'the state of the test library\'s random sequence and whether it was seeded, in place of the intrinsic\'s hidden state'),
    'src/test/framework/mlxf_test_utils.f90': (6, 'the assertion totals, the suite and failure records of the test library, and the record of the worst compared element since the last assertion'),
}
MAX_DUMMIES = 5
# the largest library file (rule size), and the files above it with their line count; may only shrink
MAX_LINES = 1000
SIZE_LEDGER = {}
# public blocks not packed yet (rule publist), count of single-name lines; may only shrink
PUBLIST_LEDGER = {}
# test code that asks MLX for the GPU count itself (rule devquery); may only shrink
DEVQUERY_LEDGER = {
    'src/core/runtime/mlxf_device_tester.f90': (2, 'tests mlx_device_count itself: a stable, non-negative count'),
}
# test code that asks mlx_metal_is_available itself (rule devquery), each a question about Metal, not about a GPU;
# may only shrink
METALQUERY_LEDGER = {
    'src/core/runtime/mlxf_device_tester.f90': (2, 'tests mlx_metal_is_available itself: a stable answer'),
    'test/mlxf_test_exec.f90': (1, 'a guard member that needs Metal\'s allocator skips on a CUDA build with a GPU'),
}
# test code that selects a device and does not hand back the one it found (rule devrestore), counted in
# procedures; may only shrink
DEVRESTORE_LEDGER = {
    'src/core/io/mlxf_io_tester.f90': (1, 'golden_prepare writes the golden files (golden=<dir>), a process of its own, on the CPU device their function files record'),
    'src/core/runtime/mlxf_device_tester.f90': (1, 'test_device_info asks for an unknown device type: the selection is refused and the device stays'),
}
# (module, constant) -> reason: a constant another module imports from outside src/defs, argued here
DEFS_EXCEPTIONS = {}
ENTRY_CALLS = ('mlxf_enter', 'mlxf_guard_thread', 'mlxf_require_device')
# helpers an entry may call first instead: each must itself open with an entry call
ENTRY_HELPERS = ('mlxf_unary', 'mlxf_binary', 'mlxf_weak_scalar', 'mlxf_int_op', 'mlxf_dtype_op', 'mlxf_vector_op', 'mlxf_reduce_op', 'mlxf_ternary_op', 'mlxf_take_op', 'mlxf_scan_op', 'mlxf_slice_op', 'mlxf_concat_op', 'mlxf_zeros_op', 'mlxf_range_op', 'mlxf_fft_op', 'mlxf_fftn_op', 'mlxf_freq_op', 'mlxf_close_op', 'mlxf_compare_op', 'mlxf_nan_op', 'mlxf_binary_vector_op', 'mlxf_full_op', 'mlxf_binary_int_op', 'mlxf_reduce_all_op', 'mlxf_reduce_dims_op', 'mlxf_var_all_op', 'mlxf_var_op', 'mlxf_var_dims_op', 'mlxf_int2_op', 'mlxf_int3_op', 'mlxf_trace_op', 'mlxf_scan_all_op', 'mlxf_scan_plain_op', 'mlxf_scan_plain_all_op', 'mlxf_roll_op', 'mlxf_unflatten_op', 'mlxf_vector2_op', 'mlxf_strided_op', 'mlxf_count_op', 'mlxf_window_op', 'mlxf_identity_op', 'mlxf_eye_op', 'mlxf_linspace_op', 'mlxf_linspace_endpoint_op', 'mlxf_list_op', 'mlxf_vector_list_op', 'mlxf_meshgrid_op', 'mlxf_split_op', 'mlxf_split_sections_op', 'mlxf_unstack_op', 'mlxf_unstack_dim_op', 'mlxf_pad_op', 'mlxf_pad_width_op', 'mlxf_gather_op', 'mlxf_gather_single_op', 'mlxf_slice_dynamic_op', 'mlxf_scatter_op', 'mlxf_put_op', 'mlxf_ternary_vector_op', 'mlxf_text_op', 'mlxf_slice_update_op', 'mlxf_unique_op', 'mlxf_gather_mm_op', 'mlxf_masked_mm_op', 'mlxf_cpu_unary', 'mlxf_cpu_binary', 'mlxf_cpu_flag_op', 'mlxf_cpu_compare_op', 'mlxf_cpu_pair_op', 'mlxf_cpu_pair_text_op', 'mlxf_cpu_text_op', 'mlxf_cpu_unstack_op', 'mlxf_cpu_svd_op', 'mlxf_norm_op', 'mlxf_norm_text_op', 'mlxf_binary_axis_op', 'mlxf_optional_float_op', 'mlxf_addmm_op', 'mlxf_einsum_op', 'mlxf_tensordot_op', 'mlxf_conv1d_op', 'mlxf_conv2d_op', 'mlxf_conv3d_op', 'mlxf_conv_general_op', 'mlxf_conv_transpose1d_op', 'mlxf_conv_transpose2d_op', 'mlxf_conv_transpose3d_op', 'mlxf_pair_op', 'mlxf_random_key_op', 'mlxf_random_shape_op', 'mlxf_random_float_op', 'mlxf_random_int_op', 'mlxf_random_array_op', 'mlxf_random_axis_op', 'mlxf_random_axis_shape_op', 'mlxf_random_axis_int_op', 'mlxf_random_binary_op', 'mlxf_random_broadcast_op', 'mlxf_layer_norm_op', 'mlxf_rms_norm_op', 'mlxf_rope_op', 'mlxf_rope_dynamic_op', 'mlxf_attention_op', 'mlxf_load_op', 'mlxf_group_op', 'mlxf_group_peer_op', 'mlxf_group_recv_op')
# the lifetime bindings touch shared state only through a live handle: they may open with the one-thread guard
# conditional on one (between empty handles they run anywhere; nothing they do needs initialisation)
ENTRY_IF_LIVE = ('assign_array', 'kill_array', 'function_assign', 'function_kill', 'custom_kernel_assign',
                 'custom_kernel_kill', 'grad_function_assign', 'grad_function_kill', 'exporter_assign', 'exporter_kill',
                 'imported_assign', 'imported_kill', 'stream_assign', 'stream_kill', 'group_assign', 'group_kill')
ENTRY_EXEMPT = {
    'mlxf_version_string': 'pure: returns a build constant, touches no state and calls no MLX function',
    'mlxf_build_description': 'pure: returns build constants, touches no state and calls no MLX function',
}
USER_MODULE = CORE + 'mlxf.f90'
# rule scriptargs: the variables of others a script may read, each with its owner. A script that is not here reads
# none. MLXC_ROOT is CMake's: the root find_package(MLXC) searches (<Package>_ROOT), which the scripts pass on
SCRIPT_ARGUMENTS = {
    'scripts/build_mlx_deps.sh': {
        'CUDA_HOME': "NVIDIA's (and MLX's at run time): the toolkit",
        'CUDA_PATH': "NVIDIA's: the toolkit, where CUDA_HOME is not set",
        'LD_LIBRARY_PATH': "the loader's: read for the cuDNN of a site's module",
        'CMAKE_INCLUDE_PATH': "CMake's: extended for OpenBLAS's headers on Red Hat's family",
        'MODULEPATH': "the site's module system's: where the modules cuda/<version> and cudnn/<version> are",
        'MODULES_CMD': "Environment Modules': its command, asked what a module adds to the paths",
        'LMOD_CMD': "Lmod's: its command, asked the same",
    },
    'scripts/check_cuda_sources.sh': {
        'CUDA_HOME': "NVIDIA's: the toolkit",
        'LD_LIBRARY_PATH': "the loader's: extended with the toolkit's libraries for NVRTC",
    },
    'scripts/check_embed.sh': {'MLXC_ROOT': "CMake's: the package root of mlx-c, passed on"},
    'scripts/check_fetched.sh': {'MLXC_ROOT': "CMake's: the package root of mlx-c, passed on to the library's configure"},
    'scripts/check_install.sh': {'PKG_CONFIG_PATH': "pkg-config's: extended with the installed prefix"},
    'scripts/ci_annotate.sh': {'GITHUB_ACTIONS': "GitHub's: set in a job of Actions"},
    'scripts/ci_cpu_job.sh': {
        'GITHUB_STEP_SUMMARY': "GitHub's: the job's summary file",
        'MLXC_ROOT': "CMake's: the package root of mlx-c",
    },
    'scripts/ci_linux_job.sh': {
        'GITHUB_STEP_SUMMARY': "GitHub's: the job's summary file",
        'MLXC_ROOT': "CMake's: the package root of mlx-c",
    },
    'scripts/cuda_session.sh': {
        'CUDA_HOME': "NVIDIA's: the toolkit",
        'CUDA_VISIBLE_DEVICES': "NVIDIA's: the card",
        'MLXC_ROOT': "CMake's: the package root of mlx-c",
        'PRETTY_NAME': "the system's: /etc/os-release, sourced for the facts",
    },
    'scripts/mlxf_build_jobs.sh': {
        'CMAKE_BUILD_PARALLEL_LEVEL': "CMake's: the build's jobs",
        'NUMBER_OF_PROCESSORS': "Windows's: the processors, where nothing else counts them",
    },
    'scripts/release_gate.sh': {'MLXC_ROOT': "CMake's: the package root of mlx-c, passed on"},
    'scripts/run_parts.sh': {
        'CUDA_VISIBLE_DEVICES': "NVIDIA's: the card the guard reads",
        'MLX_ENABLE_TF32': "MLX's: kept when set, else 0",
    },
    'scripts/run_workflow.sh': {'MLX_ENABLE_TF32': "MLX's: kept when set, else 0"},
}
# everybody's: POSIX's (HOME, PATH, PWD, TMPDIR), bash's own (BASH_SOURCE, PIPESTATUS, SECONDS), the loader's
# $ORIGIN, which is written into a run path and never expanded, and $NF, the last field in the awk programs
SCRIPT_SHELL_NAMES = ('HOME', 'PATH', 'PWD', 'TMPDIR', 'BASH_SOURCE', 'PIPESTATUS', 'SECONDS', 'ORIGIN', 'NF')
SHELL_HEREDOC = re.compile(r'<<-?\s*([\'"])(\w+)\1')
SHELL_FUNCTION = re.compile(r'^(\s*)(?:function\s+)?[A-Za-z_]\w*\s*\(\)\s*\{(.*)$')
SHELL_SOURCE = re.compile(r'(?:^|[\s;&|])(?:source|\.)\s+\S.*?([\w.-]+\.sh)\b')
SHELL_USE = re.compile(r'(?<!\\)\$\{?[#!]?([A-Z][A-Z0-9_]*)')
SHELL_UNSET_READ = re.compile(r'(?<!\\)\$\{([A-Z][A-Z0-9_]*):?-\}')
SHELL_ASSIGN = re.compile(r'(?:^|[\s;({])([A-Z][A-Z0-9_]*)\+?=')
SHELL_DECLARE = re.compile(r'\b(?:for|local|read(?:\s+-\w+)*)\s+((?:[A-Za-z_]\w*\s+)*[A-Za-z_]\w*)')
FIND_PACKAGE = re.compile(r'\bfind_package\s*\(([^)]*)\)', re.I)
PARITY_LEDGER = 'scripts/mlxc_parity.txt'
PARITY_PLAN = 'doc/implementation_notes/completed/mlxf_mlxc_parity.md'
PARITY_CLASSES = ('public', 'plumbing', 'internal', 'excluded', 'pending', 'backport')
PARITY_PHASES = range(1, 9)
# the mlx-c release the ledger lists: the minimum; a newer one's differences are warnings, an older one fails
PARITY_MLXC_VERSION = '0.8.0'
# the pending lines of the ledger; may only shrink
PARITY_PENDING = 0
MIRROR_LEDGER = 'scripts/toy_mirror.txt'
SEAM_LEDGER = 'scripts/toy_seam.txt'
SEAM_CLASSES = ('host', 'glue', 'device', 'pending')
# the pending lines of the seam ledger; may only shrink
SEAM_PENDING = 0
# the failures a CUDA session expects (rule xfail): suite and message, with the stable upstream exception ID that
# owns the defect; may only shrink, and only a defect of MLX enters, never a rounding miss of the library
XFAIL_LEDGER = {('fast', 'a negative integer parameter compiles'): 40}
XFAIL_USER = 'src/test/framework/mlxf_test_utils.f90'
XFAIL_RECORDS = 'doc/policies/test_environment_policy.md'
XFAIL_ENTRY = re.compile(r"\bexpected_failure\s*\(\s*'([^']*)'\s*,\s*'([^']*)'\s*,\s*(\d+)\s*\)")
XFAIL_CONSTRUCTOR = re.compile(r'\bexpected_failure\s*\(')
XFAIL_NAME = re.compile(r'\bCUDA_EXPECTED\b')
XFAIL_RECORD = re.compile(r'(?m)^### CUDA exception (\d+)\s*$')
# the module of the opaque type: a host module every class may import, a device module included
SEAM_OPAQUE = 'mlxf_toy_device_work'
# the suffix of a glue submodule and of its procedures, and the definition its body stands under
SEAM_SUFFIX = '_mlx'
SEAM_DEFINE = 'USE_MLX'
GENERATED_C = re.compile(r'^mlxf_c_\w+$')
TOY_DIR = 'src/test/toys/'
TOY_PREFIX = 'mlxf_toy_'
SIMPLE_PREFIX = 'simple_'
MIRROR_COMMIT = re.compile(r'^#.*\bSIMPLE\b.*\bcommit\s+[0-9a-f]{7,40}\b', re.I)


def sources(root):
    out = []
    for top in TOPS:
        for d, dirs, files in os.walk(os.path.join(root, top)):
            dirs[:] = sorted(x for x in dirs if not x.startswith('.'))
            for f in sorted(files):
                if f.endswith(('.f90', '.F90')):
                    out.append(os.path.relpath(os.path.join(d, f), root).replace(os.sep, '/'))
    return out


def read(root, rel):
    with open(os.path.join(root, rel), encoding='utf-8', errors='replace') as h:
        return h.read()


BLOCK = re.compile(r'^\s*(\w+\s*:\s*)?block\s*$', re.I)
GOTO = re.compile(r'\bgo\s*to\b', re.I)
IF_OPEN = re.compile(r'^\s*(else\s*)?if\((?!\s)', re.I)
IF_THEN = re.compile(r'[^\s(]\)\s*then\b', re.I)
IFACE_OP = re.compile(r'^\s*interface\s+(operator|assignment)\s*\(', re.I)
THROW = re.compile(r'\bTHROW_(HARD|WARN)\s*\(')
TYPED_CTOR = re.compile(r'\[\s*character\s*\(\s*(len\s*=\s*)?[^)]*\)\s*::', re.I)
LITERAL = re.compile(r"('[^']*')+|(\"[^\"]*\")+")
# a stop statement, also as the action of a one-line if: `if( cond ) error stop 3`
STOP = re.compile(r'(^\s*|\)\s*)(error\s+)?stop\b|\bTHROW_(HARD|WARN)\b', re.I)
PRINT = re.compile(r'\bwrite\s*\(\s*(unit\s*=\s*)?(\*|6|0|output_unit|error_unit)\s*[,)]|\bprint\s*(\*|[\'"(]|\w+\s*,)'
                   r'|[^=<>/]=\s*(output_unit|error_unit)\b', re.I)
BIND_MLX = re.compile(r'\bbind\s*\(\s*c\s*,\s*name\s*=\s*[\'"]mlx_', re.I)
LIBC_NAMES = ('strlen', 'memcpy', 'memset', 'posix_memalign', 'malloc', 'free', 'fopen', 'fclose', 'dup', 'fdopen',
              'rename', 'unlink', 'chmod', 'lstat', 'getpid', 'geteuid', 'symlink', 'link', 'mkdir', 'rmdir',
              'setenv', 'getenv', 'putenv', 'unsetenv')
BIND_LIBC = re.compile(r'\bbind\s*\(\s*c\s*,\s*name\s*=\s*[\'"](' + '|'.join(LIBC_NAMES) + r')[\'"]', re.I)
USE_MLXF = re.compile(r'^\s*use\s+mlxf\s*(,|$)', re.I)
PROC_END = re.compile(r'^\s*end\s*(subroutine|function)\b', re.I)


def raw_code(line):
    """the line without its comment, string contents kept (for bind(c, name='...'))"""
    out, quote = [], None
    for c in line:
        if quote:
            out.append(c)
            if c == quote:
                quote = None
        elif c in '\'"':
            quote = c
            out.append(c)
        elif c == '!':
            break
        else:
            out.append(c)
    return ''.join(out)


INNER_CONTAINS_LINE = re.compile(r'^\s+contains\s*$', re.I)
TYPE_OPEN_LINE = re.compile(r'^\s*type\b(?!\s*\()(?!\s+is\b)', re.I)
TYPE_CLOSE_LINE = re.compile(r'^\s*end\s*type\b', re.I)


def check_inner_contains(rel, lines, out):
    """a contains inside a procedure has a blank line on each side; a derived type's contains (its type-bound
    procedures) is exempt, and so is a module-level contains (the restyle pass places those)"""
    in_type = False
    for n, raw in enumerate(lines, 1):
        code = code_of(raw)
        if TYPE_CLOSE_LINE.match(code):
            in_type = False
        elif TYPE_OPEN_LINE.match(code):
            in_type = True
        if in_type or not INNER_CONTAINS_LINE.match(code):
            continue
        if n >= 2 and lines[n - 2].strip():
            out.append('%s:%d: layout: a contains inside a procedure needs a blank line before it' % (rel, n))
        if n < len(lines) and lines[n].strip():
            out.append('%s:%d: layout: a contains inside a procedure needs a blank line after it' % (rel, n))


def check_layout(rel, lines, out):
    for n, raw in enumerate(lines, 1):
        code = code_of(raw)
        if BLOCK.match(code):
            out.append('%s:%d: layout: a block construct (declarations at the top; a passage that needs a scope is a procedure)' % (rel, n))
        if GOTO.search(code):
            out.append('%s:%d: layout: goto' % (rel, n))
        if raw.lstrip().startswith('!>') or re.search(r'\s!>', raw):
            out.append('%s:%d: layout: a !> comment' % (rel, n))
        if IF_OPEN.match(code) or IF_THEN.search(code):
            out.append('%s:%d: layout: write if( cond )then, a blank inside the condition\'s parentheses' % (rel, n))
        if IFACE_OP.match(code):
            out.append('%s:%d: layout: an interface operator/assignment block (bind the operator as a type-bound generic)' % (rel, n))
        if THROW.search(code) and code.rstrip().endswith('&') or re.search(r'\bTHROW_(HARD|WARN)\s*(&\s*)?$', code.rstrip()):
            out.append('%s:%d: layout: a THROW macro continued over lines (use a named message variable)' % (rel, n))


def first_element(text):
    depth = 0
    for k, c in enumerate(text):
        if c in '([':
            depth += 1
        elif c in ')]':
            if depth == 0:
                return text[:k].strip()
            depth -= 1
        elif c == ',' and depth == 0:
            return text[:k].strip()
    return text.strip()


def check_ctor(rel, codes, out):
    for n, line in logical_lines(codes):
        for m in TYPED_CTOR.finditer(line):
            first = first_element(line[m.end():])
            if not first or LITERAL.fullmatch(first):
                continue
            depth = 0
            for c in line[:m.start()]:
                depth += (c == '(') - (c == ')')
            if depth > 0:
                out.append('%s:%d: layout: a typed character constructor of non-literal elements passed as an '
                           'argument (assign it to a local first)' % (rel, n))


PUBLIC_HEAD = re.compile(r'^\s*public\s*::', re.I)


def publist_singles(codes):
    """the physical lines, but the last, of a continued public :: statement that hold a single name"""
    singles, inside = [], False
    for n, code in enumerate(codes, 1):
        part = code.strip()
        if not inside:
            if not PUBLIC_HEAD.match(part) or not part.endswith('&'):
                continue
            inside, part = True, re.sub(r'^public\s*::', '', part, flags=re.I)
        elif not part or part.startswith('#'):
            continue
        last = not part.endswith('&')
        names = [x for x in part.strip('&').split(',') if x.strip().strip('&').strip()]
        if not last and len(names) == 1:
            singles.append(n)
        if last:
            inside = False
    return singles


def check_inf(root, files, out):
    for d in sorted(set(os.path.dirname(f) for f in files)):
        inf = os.path.join(d, os.path.basename(d) + '.inf')
        path = os.path.join(root, inf)
        if not os.path.isfile(path) or not read(root, inf).strip():
            out.append('%s: inf: missing or empty (one line describing the directory)' % inf)


def check_surface(rel, lines, out):
    """a module (not a submodule) under src/core restricts: a public :: block, a bare private, no public attribute"""
    stmts = statements(lines)
    if not any(re.match(r'^module\s+\w+$', s, re.I) for s in stmts):
        return
    has_private = has_public = False
    depth = 0
    for s in stmts:
        low = s.lower()
        if re.match(r'^contains\b', low):
            break
        if re.match(r'^(abstract\s+)?interface\b', low) or re.match(r'^type\b(?!\s*\()', low):
            depth += 1
            continue
        if re.match(r'^end\s*(interface|type)\b', low):
            depth -= 1
            continue
        if depth:
            continue
        if low == 'private':
            has_private = True
        elif re.match(r'^public\s*::', low):
            has_public = True
        elif '::' in low and re.search(r',\s*public\b', low.split('::', 1)[0]):
            out.append('%s: surface: a public attribute on a declaration (list it in the public :: block)' % rel)
    if not (has_private and has_public):
        out.append('%s: surface: a library module declares one public :: block and a bare private' % rel)


def check_cbstop(rel, lines, out):
    """no stop inside the body of a bind(c) procedure (outside interface blocks)"""
    stmts = []
    for n, (start, s) in enumerate(logical_lines([code_of(l) for l in lines])):
        stmts.append((start, s))
    iface, inside, name = 0, False, ''
    for start, s in stmts:
        low = s.strip().lower()
        if re.match(r'^(abstract\s+)?interface\b', low):
            iface += 1
            continue
        if re.match(r'^end\s*interface\b', low):
            iface -= 1
            continue
        if iface:
            continue
        m = PROC_HEAD.match(s)
        if m and not inside and re.search(r'\bbind\s*\(\s*c\b', low):
            inside, name = True, m.group(2)
            continue
        if inside and PROC_END.match(s):
            inside = False
            continue
        if inside and STOP.search(s):
            out.append('%s:%d: cbstop: a stop inside %s, which C++ calls (return a status instead)' % (rel, start, name))


def module_variables(lines):
    stmts = statements(lines)
    found, scope, depth = [], None, 0
    for s in stmts:
        low = s.lower()
        if scope is None:
            if re.match(r'^module\s+\w+$', low) or re.match(r'^submodule\s*\(', low):
                scope = 'spec'
            continue
        if re.match(r'^contains\b', low) or re.match(r'^end\s*(sub)?module\b', low):
            scope = None
            continue
        if re.match(r'^(abstract\s+)?interface\b', low) or re.match(r'^type\b(?!\s*\()', low) or re.match(r'^enum\b', low):
            depth += 1
            continue
        if re.match(r'^end\s*(interface|type|enum)\b', low):
            depth -= 1
            continue
        if depth or '::' not in s:
            continue
        attrs = low.split('::', 1)[0]
        if re.match(r'^(public|private|protected|use|import|generic|procedure\s*::|save\s*::|external|intrinsic)\b', low):
            continue
        if re.search(r'\bparameter\b', attrs) or re.match(r'^procedure\b', attrs) and 'pointer' not in attrs:
            continue
        if not re.match(r'^(integer|real|logical|complex|character|type\s*\(|class\s*\(|double\s+precision|procedure)', attrs):
            continue
        names = re.sub(r'\[[^\]]*\]|\(/.*?/\)', '', s.split('::', 1)[1])
        names = re.sub(r'\([^()]*(\([^()]*\))?[^()]*\)', '', names)
        names = re.sub(r'=[^,]*', '', names)
        found.extend(n.strip() for n in names.split(',') if n.strip())
    return found


def dummies_of(stmt, name):
    """the dummy names of a procedure head (the first parenthesized list after its name)"""
    rest = stmt[stmt.lower().index(name.lower()) + len(name):].lstrip()
    if not rest.startswith('('):
        return []
    depth, inner = 0, ''
    for c in rest:
        if c == '(':
            depth += 1
            if depth == 1:
                continue
        elif c == ')':
            depth -= 1
            if depth == 0:
                break
        inner += c
    return [d.strip() for d in inner.split(',') if d.strip()]


def check_arity(rel, lines, out, mirrored=()):
    """mirrored: the procedures of this file's toy module that keep SIMPLE's dummy list"""
    for start, stmt in logical_lines([code_of(l) for l in lines]):
        m = PROC_HEAD.match(stmt)
        if not m or re.search(r'\bbind\s*\(\s*c\b', stmt, re.I):
            continue
        name = m.group(2).lower()
        if name in mirrored or (name.endswith(SEAM_SUFFIX) and name[:-len(SEAM_SUFFIX)] in mirrored):
            continue
        n = len(dummies_of(stmt, m.group(2)))
        if n > MAX_DUMMIES:
            out.append('%s:%d: arity: %s has %d dummy arguments, above %d (pass a spec type)' %
                       (rel, start, m.group(2), n, MAX_DUMMIES))


def public_names(root):
    """the lower-case names of the public statements of the user module"""
    path = os.path.join(root, USER_MODULE)
    if not os.path.isfile(path):
        return set()
    names = set()
    for s in statements(read(root, USER_MODULE).split('\n')):
        m = re.match(r'^public\s*::(.*)$', s, re.I)
        if m:
            names |= set(n.strip().lower() for n in m.group(1).split(',') if n.strip())
    return names


def library_functions(api):
    """the public names ctorcall matches: the library's own, not the generics named after intrinsics"""
    return set(n for n in api if n.startswith(('mlx_', 'mlxf_')))


def check_ctorcall(rel, lines, api, out):
    for start, name in ctorcall_findings(lines, library_functions(api)):
        out.append('%s:%d: ctorcall: %s(...) inside an array constructor (a function result there is '
                   'never finalized: assign it to a variable first)' % (rel, start, name))


def exported_handle_functions(lines):
    """the functions with a handle result that a file defines, and the generics that hold one of them"""
    names = handle_functions(lines, handle_names(lines))
    generic = None
    for s in statements(lines):
        m = re.match(r'^interface\s+([a-z_]\w*)\s*$', s, re.I)
        if m:
            generic = m.group(1).lower()
        elif re.match(r'^end\s*interface\b', s, re.I):
            generic = None
        elif generic:
            m = re.match(r'^(?:module\s+)?procedure\b\s*(?:::)?(.*)$', s, re.I)
            if m and any(n.strip().lower() in names for n in m.group(1).split(',')):
                names.add(generic)
    return names


def check_ctorexpr(rel, lines, out, tree_functions=()):
    for start, e in ctorexpr_findings(lines, set(tree_functions) & imported_names(lines)):
        out.append('%s:%d: ctorexpr: %s inside an array constructor refers to a handle and is not a bare '
                   'designator (its result is never finalized: assign it to a variable first)' % (rel, start, e))


def check_reexport_mlxc(root, out):
    if not os.path.isfile(os.path.join(root, USER_MODULE)):
        return
    for start, stmt in logical_lines([code_of(l) for l in read(root, USER_MODULE).split('\n')]):
        if re.match(r'^\s*(public|use)\b', stmt, re.I) and re.search(r'\bmlxc_\w+', stmt, re.I):
            out.append('%s:%d: reexport: the user module names the generated layer (%s)' %
                       (USER_MODULE, start, re.search(r'\bmlxc_\w+', stmt, re.I).group(0)))


USE_ONLY = re.compile(r'^\s*use\s*(?:,\s*intrinsic\s*::\s*|\s+)(\w+)\s*,\s*only\s*:(.*)$', re.I)


def module_of(lines):
    """the name of the module (not submodule) a file declares, lower case; None if none"""
    for s in statements(lines):
        m = re.match(r'^module\s+(\w+)$', s, re.I)
        if m:
            return m.group(1).lower()
    return None


def module_constants(lines):
    """the named constants declared in a module's specification part, lower case"""
    found, depth = set(), 0
    for s in statements(lines):
        low = s.lower()
        if re.match(r'^contains\b', low):
            break
        if re.match(r'^(abstract\s+)?interface\b', low) or re.match(r'^type\b(?!\s*\()', low):
            depth += 1
            continue
        if re.match(r'^end\s*(interface|type)\b', low):
            depth -= 1
            continue
        if depth or '::' not in s or not re.search(r'\bparameter\b', low.split('::', 1)[0]):
            continue
        names = re.sub(r'\[[^\]]*\]', '', s.split('::', 1)[1])
        names = re.sub(r'\([^()]*(\([^()]*\))?[^()]*\)', '', names)
        names = re.sub(r'=[^,]*', '', names)
        found.update(n.strip().lower() for n in names.split(',') if n.strip())
    return found


def module_records(lines):
    """the behaviourless derived types of a module's specification part, lower case: no type-bound procedure
    and no private component. A type with either is a class and stays with its behaviour"""
    found, name, body, depth = set(), None, [], 0
    for s in statements(lines):
        low = s.lower()
        if re.match(r'^contains\b', low) and name is None and depth == 0:
            break
        if re.match(r'^(abstract\s+)?interface\b', low):
            depth += 1
            continue
        if re.match(r'^end\s*interface\b', low):
            depth -= 1
            continue
        if depth:
            continue
        m = re.match(r'^type\s*(?:,\s*([^:]*))?::\s*(\w+)\s*$|^type\s+(\w+)\s*$', low)
        if name is None and m and not re.match(r'^type\s*\(', low):
            attrs = m.group(1) or ''
            name, body = (m.group(2) or m.group(3)), []
            if 'abstract' in attrs or re.search(r'\bbind\s*\(\s*c\b', attrs):
                name = '-'           # an abstract or interoperable type is no record of this rule
            continue
        if name is not None and re.match(r'^end\s*type\b', low):
            if name != '-' and not any(re.match(r'^contains\b', b) or re.match(r'^private\b', b) or
                                       ('::' in b and re.search(r'\bprivate\b', b.split('::', 1)[0]))
                                       for b in body):
                found.add(name)
            name = None
            continue
        if name is not None:
            body.append(low)
    return found


def use_imports(lines):
    """(line, module, imported names) of every use statement with an only: list; a rename yields its target"""
    out = []
    for start, stmt in logical_lines([code_of(l) for l in lines]):
        m = USE_ONLY.match(stmt)
        if not m:
            continue
        names = [n.split('=>')[-1].strip().lower() for n in m.group(2).split(',') if n.strip()]
        out.append((start, m.group(1).lower(), names))
    return out


def is_defs(rel):
    """a defs module: src/defs, or the one defs module of test code"""
    return rel.startswith(DEFS) or rel == TEST_DEFS


def check_handles(root, files, out):
    """every handle type has a finalizer and a defined assignment"""
    found = {}
    for rel in files:
        if not rel.startswith(CORE):
            continue
        codes = [code_of(l).strip().lower() for l in read(root, rel).split('\n')]
        name, start, body = None, 0, []
        for k, c in enumerate(codes, 1):
            m = re.match(r'^type\s*(?:,[^:]*)?::\s*(\w+)\s*$', c)
            if m and m.group(1) in HANDLE_TYPES:
                name, start, body = m.group(1), k, []
            elif name and re.match(r'^end\s*type\b', c):
                found.setdefault(name, []).append((rel, start, body))
                name = None
            elif name:
                body.append(c)
    for name in HANDLE_TYPES:
        defs = found.get(name, [])
        if len(defs) != 1:
            out.append('%s: handle: %s is a handle type (HANDLE_TYPES) defined %d times under src/core, not once'
                       % (USER_MODULE, name, len(defs)))
            continue
        rel, start, body = defs[0]
        if not any(re.match(r'^final\s*::', c) for c in body):
            out.append('%s:%d: handle: %s holds an MLX handle and has no final procedure' % (rel, start, name))
        if not any(re.match(r'^generic\b.*::\s*assignment\s*\(\s*=\s*\)', c) for c in body):
            out.append('%s:%d: handle: %s holds an MLX handle and has no defined assignment' % (rel, start, name))


def check_defs(root, files, out):
    """exported = defs, local = stay; and the form of a defs module"""
    owners, records = {}, {}
    for rel in files:
        if is_defs(rel):
            continue
        lines = read(root, rel).split('\n')
        mod = module_of(lines)
        if mod:
            owners[mod] = module_constants(lines)
            records[mod] = module_records(lines)
    for rel in files:
        lines = read(root, rel).split('\n')
        me = module_of(lines)
        for start, mod, names in use_imports(lines):
            if mod == me or mod not in owners:
                continue
            for n in names:
                if n in owners[mod] and (mod, n) not in DEFS_EXCEPTIONS:
                    out.append('%s:%d: defs: %s is a constant of %s that another module imports; declare it in '
                               'src/defs, or for test code in %s (exported = defs, local = stay)' % (rel, start, n.upper(), mod, TEST_DEFS))
                if n in records[mod] and (mod, n) not in DEFS_EXCEPTIONS:
                    out.append('%s:%d: defs: %s is a behaviourless type of %s that another module imports; declare it '
                               'in src/defs, or for test code in %s (a class, with type-bound procedures or private '
                               'components, stays with its module)' % (rel, start, n, mod, TEST_DEFS))
        if not is_defs(rel):
            continue
        privates, imported = set(), set()
        for start, stmt in logical_lines([code_of(l) for l in lines]):
            low = stmt.strip().lower()
            if re.match(r'^contains\b', low):
                out.append('%s:%d: defs: a defs module holds constants and types, no procedures' % (rel, start))
            if low == 'private' or re.match(r'^public\b', low) or \
                    ('::' in low and re.search(r',\s*public\b', low.split('::', 1)[0])):
                out.append('%s:%d: defs: a defs module is public by default: no public statement or attribute, '
                           'no bare private' % (rel, start))
            m = re.match(r'^private\s*::(.*)$', low)
            if m:
                privates.update(n.strip() for n in m.group(1).split(',') if n.strip())
        for start, mod, names in use_imports(lines):
            imported.update(names)
            if not mod.startswith('mlxf_c_') and mod not in ('iso_c_binding', 'iso_fortran_env'):
                out.append('%s:%d: defs: a defs module imports only the generated layer and the intrinsic modules '
                           '(not %s)' % (rel, start, mod))
        for n in sorted(imported - privates):
            out.append('%s: defs: %s is imported but not in a private :: statement (an installed .mod would '
                       're-export it)' % (rel, n))


def api_entries(root, files, api):
    """the procedures that implement the user API: public procedures, specifics of public generics, and the
    bindings of public types (final excluded)"""
    entries = {}
    for rel in files:
        if not rel.startswith(CORE) or rel.endswith('_tester.f90'):
            continue
        stmts = statements(read(root, rel).split('\n'))
        generic = None
        ptype = None
        for st in stmts:
            low = st.lower()
            m = re.match(r'^interface\s+(\w+(?:\s*\([^)]*\))?)\s*$', low)
            if m:
                generic = re.sub(r'\s+', '', m.group(1))
                continue
            if low.startswith('end interface'):
                generic = None
                continue
            if generic and generic in api:
                m = re.match(r'^module\s+procedure\s+(.*)$', low)
                if m:
                    for n in m.group(1).split(','):
                        entries[n.strip()] = generic
                m = re.match(r'^module\b.*\b(subroutine|function)\s+(\w+)', low)
                if m:
                    entries[m.group(2)] = generic
            m = re.match(r'^type\s*(?:,[^:]*)?::\s*(\w+)\s*$|^type\s+(\w+)\s*$', low)
            if m:
                ptype = (m.group(1) or m.group(2))
                continue
            if low.startswith('end type'):
                ptype = None
                continue
            if ptype and ptype in api:
                m = re.match(r'^procedure\b[^:]*::\s*(\w+)\s*(?:=>\s*(\w+))?$', low)
                if m:
                    entries[m.group(2) or m.group(1)] = '%s%%%s' % (ptype, m.group(1))
                m = re.match(r'^generic\b[^:]*::\s*(.*?)\s*=>\s*(.*)$', low)
                if m:
                    for n in m.group(2).split(','):
                        entries[n.strip()] = re.sub(r'\s+', '', m.group(1))
    for name in api:
        entries.setdefault(name, name)
    return entries


def first_statements(root, files):
    """procedure name -> (rel, line, first executable statement) for every procedure in src/core"""
    firsts = {}
    for rel in files:
        if not rel.startswith(CORE) or rel.endswith('_tester.f90'):
            continue
        ls = logical_lines([code_of(l) for l in read(root, rel).split('\n')])
        k = 0
        while k < len(ls):
            start, st = ls[k]
            m = PROC_HEAD.match(st)
            if m and not re.match(r'^\s*module\s+procedure\b', st, re.I):
                name = m.group(2).lower()
                j = k + 1
                while j < len(ls):
                    t = ls[j][1].strip()
                    tl = t.lower()
                    if not t or tl.startswith(('use ', 'use,', 'implicit', 'import')) or \
                            (re.match(r'^(integer|real|logical|complex|character|type|class|procedure)\b', tl)
                             and '::' in t):
                        j += 1
                        continue
                    break
                # an interface body ends after its declarations: only implementations are recorded
                if j < len(ls) and not re.match(r'^end\s*(subroutine|function)\b', ls[j][1].strip(), re.I):
                    firsts.setdefault(name, (rel, ls[j][0], ls[j][1].strip()))
            k += 1
    return firsts


def check_entry(root, files, api, out):
    entries = api_entries(root, files, api)
    firsts = first_statements(root, files)
    opens = re.compile(r'^call\s+(%s)\s*\(' % '|'.join(ENTRY_CALLS + ENTRY_HELPERS), re.I)
    base = re.compile(r'^call\s+(%s)\s*\(' % '|'.join(ENTRY_CALLS), re.I)
    if_live = re.compile(r'^if\s*\(\s*c_associated\(.*\)\s*\)\s*call\s+mlxf_guard_thread\s*\(', re.I)
    for helper in ENTRY_HELPERS:
        if helper in firsts and not base.match(firsts[helper][2]):
            rel, line, st = firsts[helper]
            out.append('%s:%d: entry: the guarded helper %s does not open with an entry call' % (rel, line, helper))
    for name, public in sorted(entries.items()):
        if name not in firsts or name in ENTRY_EXEMPT or name in ENTRY_CALLS:
            continue
        rel, line, st = firsts[name]
        if name in ENTRY_IF_LIVE and if_live.match(st):
            continue
        if not opens.match(st):
            out.append('%s:%d: entry: %s (%s) does not open with an entry call (mlxf_enter first, before any '
                       'operand is touched)' % (rel, line, name, public))


def cmake_files(root):
    out = []
    for d, dirs, files in os.walk(root):
        rel_d = os.path.relpath(d, root).replace(os.sep, '/')
        dirs[:] = sorted(x for x in dirs if not x.startswith('.') and not (rel_d == '.' and x.startswith('build')))
        for f in sorted(files):
            if f == 'CMakeLists.txt' or (rel_d == 'cmake' and f.endswith('.cmake')):
                out.append(os.path.relpath(os.path.join(d, f), root).replace(os.sep, '/'))
    return out


FFTW_HOME = 'src/test/framework/mlxf_test_fftw.f90'
FFTW_NAME = re.compile(r'\bfftwf_\w+', re.I)
BIND_FFTW = re.compile(r'\bbind\s*\(\s*c\s*,\s*name\s*=\s*[\'"]fftw', re.I)
HAVE_FFTW = re.compile(r'\bMLXF_HAVE_FFTW\b')
# the library's CMake and package files, which never name FFTW (test/CMakeLists.txt links it to mlxf_test_exec)
LIBRARY_CMAKE = ('CMakeLists.txt', 'src/CMakeLists.txt')


def check_fftw(root, files, out):
    for rel in files:
        lines = read(root, rel).split('\n')
        for k, line in enumerate(lines, 1):
            raw = raw_code(line)
            if rel != FFTW_HOME and (FFTW_NAME.search(raw) or BIND_FFTW.search(raw)):
                out.append('%s:%d: fftw: an FFTW name or binding outside %s' % (rel, k, FFTW_HOME))
            if (rel.startswith(CORE) or rel.startswith(DEFS)) and HAVE_FFTW.search(line):
                out.append('%s:%d: fftw: the library names MLXF_HAVE_FFTW' % (rel, k))
    lib = list(LIBRARY_CMAKE)
    cmake_dir = os.path.join(root, 'cmake')
    if os.path.isdir(cmake_dir):
        lib += ['cmake/' + f for f in sorted(os.listdir(cmake_dir)) if os.path.isfile(os.path.join(cmake_dir, f))]
    for rel in lib:
        if not os.path.isfile(os.path.join(root, rel)):
            continue
        for k, line in enumerate(read(root, rel).split('\n'), 1):
            if re.search(r'fftw', re.sub(r'#.*', '', line), re.I):
                out.append('%s:%d: fftw: the library\'s CMake or package file names FFTW' % (rel, k))
    return out


# rule ownrandom: the intrinsic generator's names, not a longer name that holds one (mlx_random_seed)
OWNRANDOM = re.compile(r'(?<![\w%])random_(number|seed|init)\b', re.I)


def check_ownrandom(rel, codes, out):
    for k, c in enumerate(codes, 1):
        m = OWNRANDOM.search(c)
        if m:
            out.append('%s:%d: ownrandom: %s is the runtime library\'s generator; draw with seeded_random after '
                       'set_fixed_seed (mlxf_test_random)' % (rel, k, m.group(0).lower()))


NANMAX = re.compile(r'(?<![\w%])maxval\s*\(\s*abs\s*\(', re.I)
# an assignment whose right side opens with max( and holds an abs(: the scalar accumulation of an error
NANMAX_SCALAR = re.compile(r'=\s*max\s*\(.*(?<![\w%])abs\s*\(', re.I)
NANMAX_HOME = 'src/test/framework/mlxf_test_reduce.f90'
TOP_DIRS = re.compile(r'\$\{CMAKE_(SOURCE|BINARY)_DIR\}')


def check_nanmax(rel, lines, out, counts):
    if rel == NANMAX_HOME:
        return
    if not (rel.startswith('src/test/') or rel.startswith('test/') or rel.endswith('_tester.f90')):
        return
    for start, stmt in logical_lines([code_of(l) for l in lines]):
        if NANMAX.search(stmt) and not re.search(r'\bdim\s*=', stmt, re.I):
            out.append('%s:%d: nanmax: maxval(abs(...)) may skip a NaN; reduce with nan_maxval '
                       '(mlxf_test_reduce)' % (rel, start))
        if NANMAX_SCALAR.search(stmt):
            if rel in NANMAX_LEDGER:
                counts[rel] = counts.get(rel, 0) + 1
            else:
                out.append('%s:%d: nanmax: x = max(x, abs(...)) may keep x when the error is a NaN; accumulate '
                           'with nan_max or reduce with nan_maxval (mlxf_test_reduce)' % (rel, start))


def check_cmakeroot(root, out):
    for rel in cmake_files(root):
        for n, line in enumerate(read(root, rel).split('\n'), 1):
            if TOP_DIRS.search(re.sub(r'#.*', '', line)):
                out.append('%s:%d: cmakeroot: CMAKE_SOURCE_DIR or CMAKE_BINARY_DIR names a parent project when '
                           'mlx-fortran is embedded; use PROJECT_SOURCE_DIR, PROJECT_BINARY_DIR or '
                           'CMAKE_CURRENT_*' % (rel, n))
    return out


# rule depsroot: a path into .deps built from a variable (CMake's ${...}/.deps, the shell's $NAME/.deps or
# ${NAME}/.deps), and the one line of each file that may hold one, the default of the setting
DEPS_PATH = re.compile(r'(\$\{\w+\}|\$\w+)/\.deps\b')
DEPSROOT_DEFAULTS = {
    'CMakeLists.txt': re.compile(r'^set\(MLXF_DEPS_ROOT "\$\{PROJECT_SOURCE_DIR\}/\.deps" CACHE PATH$'),
    'scripts/build_mlx_deps.sh': re.compile(r'^\[\[ -n "\$DEPS" \]\] \|\| DEPS="\$ROOT/\.deps"$'),
}
DEPSROOT_SCRIPT = 'scripts/build_mlx_deps.sh'


def depsroot_findings(rel, text):
    found, defaults = [], 0
    default = DEPSROOT_DEFAULTS.get(rel)
    for n, line in enumerate(text.split('\n'), 1):
        if default is not None and default.match(line):
            defaults += 1
            continue
        if DEPS_PATH.search(re.sub(r'(^|\s)#.*', '', line)):
            found.append('%s:%d: depsroot: a path into .deps beside the setting; write ${MLXF_DEPS_ROOT} (CMake) or '
                         '$DEPS (the script), so that a build that fetched the library keeps MLX where it says'
                         % (rel, n))
    if default is not None and defaults != 1:
        found.append('%s: depsroot: the default of the dependency directory is one line (%s), found %d times'
                     % (rel, default.pattern, defaults))
    return found


def check_depsroot(root, out):
    for rel in cmake_files(root) + [DEPSROOT_SCRIPT]:
        out.extend(depsroot_findings(rel, read(root, rel)))
    planted = ['set(_own "${PROJECT_SOURCE_DIR}/.deps/install")', 'PREFIX="$ROOT/.deps/install$KIND"',
               'WORK="${ROOT}/.deps/work"']
    for line in planted:
        if not depsroot_findings('cmake/planted.cmake', line):
            out.append('scripts/check_rules.py: depsroot: the self-test did not find the planted path %s' % line)
    if depsroot_findings('cmake/planted.cmake', '# a comment may name ${PROJECT_SOURCE_DIR}/.deps\n'
                         'message(STATUS "into .deps")'):
        out.append('scripts/check_rules.py: depsroot: the self-test found a path in a comment or a plain mention')
    return out


FORTLSOFF_FILES = ('scripts/release_gate.sh', 'scripts/check_install.sh', '.github/workflows/ci.yml', 'README.md',
                   'doc/quickstart.md', 'doc/how2s/how2use_from_simple.md')
CONFIGURE = re.compile(r'(^|[\s;&|(`"\'])cmake\s+(-S|-B|\.\.)(\s|$|["\'`])')
# a configure of no producer: one that finds the installed package, or whose source is a consumer or the probe
SOURCE_ARG = re.compile(r'-S\s*("[^"]*"|\'[^\']*\'|\S+)')
NO_PRODUCER_SOURCE = re.compile(r'consumer|mlxc_probe')
COMPILE_OPTIONS = re.compile(r'\b(?:compile_clean|compile_debug|recompile)\.sh\b.*\s-D\w')


def fortlsoff_files(root):
    rels = [r for r in FORTLSOFF_FILES if os.path.isfile(os.path.join(root, r))]
    scripts = os.path.join(root, 'scripts')
    rels += sorted('scripts/' + f for f in os.listdir(scripts) if f.startswith('ci_') and f.endswith('.sh'))
    return rels


def check_fortlsoff(root, out):
    for rel in fortlsoff_files(root):
        lines = read(root, rel).split('\n')
        k = 0
        while k < len(lines):
            first, text = k, lines[k]
            while text.rstrip().endswith('\\') and k + 1 < len(lines):
                k += 1
                text = text.rstrip()[:-1] + ' ' + lines[k]
            k += 1
            src = SOURCE_ARG.search(text)
            producer = '-Dmlxf_DIR=' not in text and not (src and NO_PRODUCER_SOURCE.search(src.group(1)))
            if CONFIGURE.search(text) and '-DFORTLS=OFF' not in text and producer:
                out.append('%s:%d: fortlsoff: a configure of the library without -DFORTLS=OFF (the fortls target '
                           'writes into the source tree and the editor settings)' % (rel, first + 1))
            if COMPILE_OPTIONS.search(text) and '-DFORTLS=OFF' not in text:
                out.append('%s:%d: fortlsoff: CMake options for a compile script without -DFORTLS=OFF'
                           % (rel, first + 1))
    return out


GPU_COUNT = re.compile(r'\bmlx_device_count\s*\(\s*MLX_DEVICES\s*%\s*gpu\s*\)', re.I)
METAL_QUERY = re.compile(r'\bmlx_metal_is_available\s*\(', re.I)
CUDA_QUERY = re.compile(r'\bmlx_cuda_is_available\s*\(', re.I)
TEST_UTILS = 'src/test/framework/mlxf_test_utils.f90'
CONSUMER_DIR = 'test/consumer/'


def is_test_code(rel):
    return (rel.startswith('src/test/') or rel.endswith('_tester.f90') or
            (rel.startswith('test/') and '/' not in rel[len('test/'):]))


def metal_query_count(rel, codes):
    if not is_test_code(rel) or rel == TEST_UTILS or rel.startswith(CONSUMER_DIR):
        return 0
    return sum(len(METAL_QUERY.findall(c)) for c in codes)


def check_devquery(root, files, out):
    counts, metal = {}, {}
    # the self-test, on every run: a Metal query asked for a GPU in a toy's tester is counted
    planted = ['        l_gpu = mlx_metal_is_available()', '        ! mlx_metal_is_available() in a comment']
    if metal_query_count('src/test/toys/polar/planted_tester.f90', [code_of(l) for l in planted]) != 1:
        out.append('scripts/check_rules.py: devquery: self-test: a planted mlx_metal_is_available call in test '
                   'code was not counted once')
    for rel in files:
        codes = [code_of(l) for l in read(root, rel).split('\n')]
        m = metal_query_count(rel, codes)
        if m:
            metal[rel] = m
        n = sum(len(GPU_COUNT.findall(c)) for c in codes)
        if not n:
            continue
        if rel.startswith(CONSUMER_DIR) or rel == TEST_UTILS:
            for query, name in ((METAL_QUERY, 'mlx_metal_is_available'), (CUDA_QUERY, 'mlx_cuda_is_available')):
                if not any(query.search(c) for c in codes):
                    out.append('%s: devquery: a session classification asks for the GPU count without %s: a '
                               'CPU-only MLX and a GPU backend without a GPU look alike' % (rel, name))
        if is_test_code(rel) and rel != TEST_UTILS:
            counts[rel] = n
    ledger_check('devquery', counts, DEVQUERY_LEDGER, out)
    ledger_check('devquery', metal, METALQUERY_LEDGER, out)
    return out


BENCH_DIR = 'src/test/bench/'
GUARD_PREFIX = 'guard_'
DEVICE_SELECT = re.compile(r'\bcall\s+mlx_set_default_device\s*\(', re.I)
# a selection whose device is a bare name: the restore, when the name is one the procedure saved
DEVICE_SELECT_NAME = re.compile(r'\bcall\s+mlx_set_default_device\s*\(\s*(?:\w+\s*=\s*)?(\w+)\s*[,)]', re.I)
DEVICE_SAVE = re.compile(r'^\s*(\w+)\s*=\s*mlx_default_device\s*\(\s*\)\s*$', re.I)
RETURN_STMT = re.compile(r'(?:^|\))\s*return\s*$', re.I)
DEVRESTORE_UNSAVED = 'selects a device before it saved the one it found (<name> = mlx_default_device())'
DEVRESTORE_RETURN = 'returns with its own selection standing (call mlx_set_default_device(<name>) first)'
DEVRESTORE_END = 'ends with its own selection standing: its last selection does not hand back the device it found'


def devrestore_scope(rel):
    """the test code the suites of one process run: the testers and src/test, the benchmarks aside"""
    return rel.startswith('src/') and is_test_code(rel) and not rel.startswith(BENCH_DIR)


def devrestore_findings(codes):
    """(line, procedure, what) for each procedure, a guard member aside, that selects a device and, read from
    top to bottom, selects before it saved the device it found, or returns or ends with its selection standing"""
    found, stack = [], []
    for start, stmt in logical_lines(codes):
        m = PROC_HEAD.match(stmt)
        if m:
            stack.append({'name': m.group(2).lower(), 'saved': set(), 'selected': False, 'why': None})
            continue
        if not stack:
            continue
        frame = stack[-1]
        if PROC_END.match(stmt):
            stack.pop()
            if frame['selected'] and not frame['why']:
                frame['why'] = (start, DEVRESTORE_END)
            if frame['why'] and not frame['name'].startswith(GUARD_PREFIX):
                found.append((frame['why'][0], frame['name'], frame['why'][1]))
            continue
        m = DEVICE_SAVE.match(stmt)
        if m:
            frame['saved'].add(m.group(1).lower())
        elif DEVICE_SELECT.search(stmt):
            m = DEVICE_SELECT_NAME.search(stmt)
            if m and m.group(1).lower() in frame['saved']:
                frame['selected'] = False
                continue
            if not frame['saved'] and not frame['why']:
                frame['why'] = (start, DEVRESTORE_UNSAVED)
            frame['selected'] = True
        elif RETURN_STMT.search(stmt) and frame['selected'] and not frame['why']:
            frame['why'] = (start, DEVRESTORE_RETURN)
    return found


def check_devrestore(root, files, out):
    # the self-test, on every run: a loop that keeps its last device and a return before the restore are found;
    # the form that holds and a guard member are not
    planted = ['    subroutine keeps', '        do id = 1, size(devs)',
               '            call mlx_set_default_device(devs(id))', '        end do', '    end subroutine keeps',
               '    subroutine leaves', '        original = mlx_default_device()',
               '        call mlx_set_default_device(MLX_DEVICES%gpu)', '        if( n == 0 ) return',
               '        call mlx_set_default_device(original)', '    end subroutine leaves',
               '    subroutine holds', '        original = mlx_default_device()', '        do id = 1, size(devs)',
               '            call mlx_set_default_device(devs(id))', '        end do',
               '        call mlx_set_default_device(original, status=st)', '        if( n == 0 ) return',
               '    end subroutine holds',
               '    subroutine guard_planted', '        call mlx_set_default_device(MLX_DEVICES%cpu)',
               '    end subroutine guard_planted']
    if [f[1] for f in devrestore_findings([code_of(l) for l in planted])] != ['keeps', 'leaves']:
        out.append('scripts/check_rules.py: devrestore: self-test: of four planted procedures, the two that keep '
                   'their selection were not the two found')
    counts = {}
    for rel in files:
        if not devrestore_scope(rel):
            continue
        found = devrestore_findings([code_of(l) for l in read(root, rel).split('\n')])
        if not found:
            continue
        counts[rel] = len(found)
        if len(found) > DEVRESTORE_LEDGER.get(rel, (0, ''))[0]:
            for line, name, what in found:
                out.append('%s:%d: devrestore: %s %s' % (rel, line, name, what))
    ledger_check('devrestore', counts, DEVRESTORE_LEDGER, out)
    return out


DOCEX_FILES = ('README.md', 'doc/quickstart.md', 'CONTRIBUTING.md', 'doc/how2s/how2time.md')
DOCEX_MARK = re.compile(r'^<!--\s*example:\s*(test/consumer/[\w.]+\.f90)\s*-->\s*$')
DOCEX_TABLE = 'doc/quickstart.md'
DOCEX_EXAMPLE = 'test/consumer/mlxf_example_differences.f90'
DOCEX_ROW = re.compile(r'^\|\s*D(\d+)\s*\|(.*)$')
DOCEX_BLOCK = re.compile(r'^\s*!\s*D(\d+)\b')
DOCEX_GUARD = re.compile(r"guard_member\(\s*'(\w+)'", re.I)


def check_docex(root, out):
    for rel in DOCEX_FILES:
        if not os.path.isfile(os.path.join(root, rel)):
            continue
        lines = read(root, rel).split('\n')
        k = 0
        while k < len(lines):
            if not re.match(r'^```\s*fortran\s*$', lines[k].strip(), re.I):
                k += 1
                continue
            first, k = k, k + 1
            block = []
            while k < len(lines) and lines[k].strip() != '```':
                block.append(lines[k])
                k += 1
            prev = first - 1
            while prev >= 0 and not lines[prev].strip():
                prev -= 1
            m = DOCEX_MARK.match(lines[prev].strip()) if prev >= 0 else None
            if not m:
                out.append('%s:%d: docex: a fortran block without <!-- example: test/consumer/<file> --> before it'
                           % (rel, first + 1))
                continue
            src = m.group(1)
            if not os.path.isfile(os.path.join(root, src)):
                out.append('%s:%d: docex: the example %s does not exist' % (rel, first + 1, src))
                continue
            text = read(root, src).split('\n')
            n = len(block)
            if not n or not any(text[i:i + n] == block for i in range(len(text) - n + 1)):
                out.append('%s:%d: docex: the block is not a verbatim run of the lines of %s' % (rel, first + 1, src))
    if not os.path.isfile(os.path.join(root, DOCEX_TABLE)):
        return out
    guards = set(DOCEX_GUARD.findall(read(root, 'src/test/framework/mlxf_test_registry.f90')))
    blocks = {}
    if os.path.isfile(os.path.join(root, DOCEX_EXAMPLE)):
        for line in read(root, DOCEX_EXAMPLE).split('\n'):
            m = DOCEX_BLOCK.match(line)
            if m:
                blocks[m.group(1)] = blocks.get(m.group(1), 0) + 1
    rows = set()
    for n, line in enumerate(read(root, DOCEX_TABLE).split('\n'), 1):
        m = DOCEX_ROW.match(line)
        if not m:
            continue
        row, rest = m.group(1), m.group(2)
        if row in rows:
            out.append('%s:%d: docex: row D%s twice' % (DOCEX_TABLE, n, row))
        rows.add(row)
        named = set(re.findall(r'\bguard_\w+', rest))
        unknown = named - guards
        if unknown:
            out.append('%s:%d: docex: row D%s names %s, not a member of GUARDS' % (DOCEX_TABLE, n, row,
                                                                                 ', '.join(sorted(unknown))))
        elif not named and blocks.get(row, 0) != 1:
            out.append('%s:%d: docex: row D%s has %d blocks ! D%s in %s and names no guard (one is its evidence)'
                       % (DOCEX_TABLE, n, row, blocks.get(row, 0), row, DOCEX_EXAMPLE))
    for row in sorted(set(blocks) - rows, key=int):
        out.append('%s: docex: the block ! D%s has no row in %s' % (DOCEX_EXAMPLE, row, DOCEX_TABLE))
    return out


HUMANDOC_DIRS = ('doc/algorithms',)
PLAN_DIR = 'doc/implementation_notes'
# (pattern, why it does not belong on a page written for people)
HUMANDOC_LABELS = (
    (re.compile(r'§'), 'a section citation of an internal document'),
    (re.compile(r'implementation_notes/|doc/history|\bhistory/\d'), 'a path into the record; explain it here'),
    (re.compile(r'\b20\d\d-\d\d(-\d\d)?\b'), 'a date'),
    (re.compile(r'\b[KR]\d+\b'), 'a deliverable or ruling code'),
    (re.compile(r'\b[Pp]hase \d'), 'a plan phase'),
    (re.compile(r'\b[Dd]ecision \d'), 'a plan decision number'),
    (re.compile(r'\b[Rr]uling'), 'a ruling of the record'),
    (re.compile(r'\broadmap rank\b', re.I), 'a roadmap rank'),
    (re.compile(r'\b[Qq]uestion \d'), 'a question number of the record'),
    (re.compile(r'\b2500_\d\b'), 'a benchmark case label'),
    (re.compile(r'\b(TODO|FIXME|XXX)\b'), 'unfinished text'),
)
HUMANDOC_LINK = re.compile(r'\]\(([^)\s]+)\)')


def plan_names(root):
    names = set()
    for dirpath, _, fnames in os.walk(os.path.join(root, PLAN_DIR)):
        for f in fnames:
            if f.endswith('.md') and f != 'README.md':
                names.add(re.sub(r'_report$', '', f[:-3]))
    return names


def check_humandocs(root, out):
    names = plan_names(root)
    runs = re.compile(r'\b(%s)\b' % '|'.join(sorted(map(re.escape, names)))) if names else None
    for d in HUMANDOC_DIRS:
        top = os.path.join(root, d)
        if not os.path.isdir(top):
            continue
        for f in sorted(os.listdir(top)):
            if not f.endswith('.md'):
                continue
            rel = d + '/' + f
            fence = False
            for k, line in enumerate(read(root, rel).split('\n'), 1):
                if line.lstrip().startswith('```'):
                    fence = not fence
                    continue
                if fence:
                    continue
                for pat, why in HUMANDOC_LABELS:
                    m = pat.search(line)
                    if m:
                        out.append('%s:%d: humandocs: %s (%s)' % (rel, k, why, m.group(0)))
                if runs:
                    m = runs.search(line)
                    if m:
                        out.append('%s:%d: humandocs: a plan or run name of the record (%s)' % (rel, k, m.group(0)))
                for target in HUMANDOC_LINK.findall(line):
                    if re.match(r'[a-z]+:', target) or target.startswith('#'):
                        continue
                    loc = target.split('#', 1)[0]
                    if loc and not os.path.exists(os.path.normpath(os.path.join(top, loc))):
                        out.append('%s:%d: humandocs: the link %s does not resolve' % (rel, k, target))
    return out


# the procedures C++ calls and their C signatures: each dummy, passed by value (True) or by reference (False)
CALLBACKS = {
    'src/core/runtime/mlxf_error.f90': {'record_mlx_error': (('msg', True), ('data', True))},
    'src/core/compile/mlxf_compile.f90': {'invoke_callback': (('res', False), ('input', True), ('payload', True)),
                                          'delete_payload': (('payload', True),)},
    'src/core/array/mlxf_transfer_borrow.f90': {'release_buffer': (('rec', True),)},
    'src/core/transforms/mlxf_transforms.f90': {
        'invoke_vjp': (('res', False), ('primals', True), ('cotangents', True), ('outputs', True), ('payload', True)),
        'invoke_jvp': (('res', False), ('primals', True), ('tangents', True), ('argnums', False), ('num', True),
                       ('payload', True)),
        'delete_vjp_payload': (('payload', True),),
        'delete_jvp_payload': (('payload', True),)},
}


def check_cbsig(root, out):
    for rel, procs in sorted(CALLBACKS.items()):
        lines = read(root, rel).split('\n')
        for proc, dummies in sorted(procs.items()):
            head = [k for k, l in enumerate(lines)
                    if re.search(r'\b(subroutine|function)\s+%s\s*\(' % proc, code_of(l), re.I)]
            if not head:
                out.append('%s: cbsig: %s not found' % (rel, proc))
                continue
            modes = {}
            for l in lines[head[0] + 1:]:
                c = code_of(l)
                if '::' not in c:
                    break
                attrs, names = c.split('::', 1)
                for n in re.findall(r'\b(\w+)', re.sub(r'\([^)]*\)', '', names)):
                    modes[n.lower()] = bool(re.search(r'\bvalue\b', attrs, re.I))
            for dummy, by_value in dummies:
                if modes.get(dummy) != by_value:
                    out.append('%s: cbsig: %s: dummy %s must be passed %s, as C passes it' % (
                        rel, proc, dummy, 'by value (value)' if by_value else 'by reference (no value)'))
    return out


def check_findpkg(root, out):
    for rel in cmake_files(root):
        text = '\n'.join(re.sub(r'#.*', '', l) for l in read(root, rel).split('\n'))
        for m in FIND_PACKAGE.finditer(text):
            if re.search(r'\bREQUIRED\b', m.group(1)):
                n = text.count('\n', 0, m.start()) + 1
                out.append('%s:%d: findpkg: find_package(... REQUIRED) (test its _FOUND variable and fail with '
                           'a FATAL_ERROR that says how to install it)' % (rel, n))
    return out


def check_mlxpin(root, out):
    cmake = read(root, 'CMakeLists.txt')
    script = read(root, 'scripts/build_mlx_deps.sh')
    ci = read(root, '.github/workflows/ci.yml')
    for key, ref in (('MLX', 'MLX_TAG'), ('MLXC', 'MLXC_TAG')):
        m = re.search(r'^set\(MLXF_%s_PINNED_VERSION ([\d.]+)\)$' % key, cmake, re.M)
        if not m:
            out.append('CMakeLists.txt: mlxpin: no set(MLXF_%s_PINNED_VERSION <version>)' % key)
            continue
        tag = 'v' + m.group(1)
        if not re.search(r'^set\(MLXF_%s_PINNED_SHA256 [0-9a-f]{64}\)$' % key, cmake, re.M):
            out.append('CMakeLists.txt: mlxpin: no set(MLXF_%s_PINNED_SHA256 <64 hexadecimal digits>), the sum of '
                       "GitHub's archive of %s" % (key, tag))
        for rel, text, pattern in (
                ('scripts/build_mlx_deps.sh', script, r'^%s=(\S+)$' % ref),
                ('.github/workflows/ci.yml', ci, r'^  %s: (\S+)$' % ref)):
            found = re.findall(pattern, text, re.M)
            if found != [tag]:
                out.append('%s: mlxpin: %s is %s, and CMakeLists.txt pins %s (MLXF_%s_PINNED_VERSION): one pair '
                           'everywhere' % (rel, ref, ', '.join(found) or 'not set in the expected form', tag, key))
    if len(re.findall(r'^RECIPE=\d+$', script, re.M)) != 1:
        out.append('scripts/build_mlx_deps.sh: mlxpin: the recipe is one line RECIPE=<number> (the configure reads '
                   "it and builds again a checkout's prefix of another recipe)")
    pinned = re.search(r'^set\(MLXF_MLX_PINNED_VERSION ([\d.]+)\)$', cmake, re.M)
    patches = os.path.join(root, 'scripts', 'patches')
    for name in sorted(os.listdir(patches)) if os.path.isdir(patches) else []:
        if not pinned or not re.match(r'mlx-v%s-[a-z0-9-]+\.patch$' % re.escape(pinned.group(1)), name):
            out.append('scripts/patches/%s: mlxpin: not a patch of the pinned MLX (mlx-v%s-<name>.patch); '
                       'scripts/build_mlx_deps.sh applies the pinned tag\'s patches only, so carry it over to the '
                       'pin or delete it' % (name, pinned.group(1) if pinned else '<pinned version>'))
    return out


# rule apicompat: the public names of the last release and the heading that announces a removal
RELEASED_API = 'scripts/public_api_released.txt'
REMOVED_HEADING = 'Removed or changed'
PROJECT_VERSION = re.compile(r'^project\(\s*\w+\s+VERSION\s+(\d+\.\d+\.\d+)', re.M)


def released_names(text):
    """the names of a frozen list: one a line, blank lines and # comments aside"""
    return [l.strip() for l in text.split('\n') if l.strip() and not l.strip().startswith('#')]


def removed_section(notes):
    """the text under the heading "Removed or changed" of release notes, up to the next heading of its level or
    above; empty when the notes have no such heading"""
    lines = notes.split('\n')
    for i, line in enumerate(lines):
        m = re.match(r'^(#+)\s*(.*?)[\s#:]*$', line)
        if m and m.group(2).lower() == REMOVED_HEADING.lower():
            body = []
            for later in lines[i + 1:]:
                h = re.match(r'^(#+)\s', later)
                if h and len(h.group(1)) <= len(m.group(1)):
                    break
                body.append(later)
            return '\n'.join(body)
    return ''


def apicompat_findings(frozen, api, notes, notes_rel):
    """the released names the public block (api, lower case) lacks that notes do not name under the heading"""
    section = removed_section(notes)
    out = []
    for name in frozen:
        if name.lower() in api or re.search(r'(?<![\w%%])%s(?!\w)' % re.escape(name), section, re.I):
            continue
        out.append('%s: apicompat: %s was released and the public block of %s no longer has it: list it under '
                   '"%s" in %s, with what to write instead' % (RELEASED_API, name, USER_MODULE, REMOVED_HEADING,
                                                               notes_rel))
    return out


def check_apicompat(root, api, out):
    # the self-test, on every run: a planted released name the block lacks is found beside public ones, and is
    # accepted once the notes list it under the heading
    planted = 'mlx_released_then_removed'
    frozen = [planted] + sorted(api)[:3]
    notes = '# 9.9.9\n\n## %s\n\n- `%s`: write `mlx_its_successor` instead.\n\n## Added\n' % (REMOVED_HEADING, planted)
    found = apicompat_findings(frozen, api, notes.replace(planted, 'mlx_another_name'), 'notes.md')
    if len(found) != 1 or planted not in found[0]:
        out.append('%s: apicompat: self-test: a planted released name the public block lacks gave %d finding(s), '
                   'not one' % (RELEASED_API, len(found)))
    if apicompat_findings(frozen, api, notes, 'notes.md'):
        out.append('%s: apicompat: self-test: a removed name listed under "%s" was refused' % (RELEASED_API,
                                                                                           REMOVED_HEADING))
    if not os.path.isfile(os.path.join(root, RELEASED_API)):
        return out
    m = PROJECT_VERSION.search(read(root, 'CMakeLists.txt'))
    if not m:
        out.append('CMakeLists.txt: apicompat: no project(... VERSION x.y.z), whose release notes announce removals')
        return out
    notes_rel = 'doc/release_notes/%s.md' % m.group(1)
    notes = read(root, notes_rel) if os.path.isfile(os.path.join(root, notes_rel)) else ''
    out.extend(apicompat_findings(released_names(read(root, RELEASED_API)), api, notes, notes_rel))
    return out


# rule upstream: the scheduled job against the next pair, and what its shape holds
UPSTREAM_WORKFLOW = '.github/workflows/upstream.yml'
UPSTREAM_SCRIPTS = ('scripts/ci_cpu_job.sh', 'scripts/ci_linux_job.sh')
UPSTREAM_TRIGGERS = ('schedule', 'workflow_dispatch')
CI_TRIGGERS = ('push', 'pull_request', 'pull_request_target')
VERSION_NUMBER = re.compile(r'(?<![\w.])v?\d+\.\d+\.\d+(?![\w.])')


def workflow_events(text):
    """the events of a workflow's top-level on: (a block of keys, a list or one word); None when it has none"""
    lines = text.split('\n')
    for i, line in enumerate(lines):
        m = re.match(r'^[\'"]?on[\'"]?\s*:\s*(.*?)\s*(#.*)?$', line)
        if not m:
            continue
        if m.group(1):
            return [w.strip(' \'"') for w in m.group(1).strip('[]').split(',') if w.strip()]
        events, indent = [], None
        for later in lines[i + 1:]:
            if not later.strip() or later.lstrip().startswith('#'):
                continue
            if not later[0].isspace():
                break
            k = re.match(r'^(\s+)([\w-]+)\s*:', later)
            if k and (indent is None or len(k.group(1)) == indent):
                indent = len(k.group(1))
                events.append(k.group(2))
        return events
    return None


def upstream_findings(text):
    """what the workflow's text breaks of its shape"""
    out = []
    events = workflow_events(text)
    if events is None:
        out.append('no top-level on:')
        events = []
    for e in UPSTREAM_TRIGGERS:
        if e not in events:
            out.append('it does not run on %s' % e)
    for e in CI_TRIGGERS:
        if e in events:
            out.append('it runs on %s, which is ci.yml\'s: the job against the next pair runs on a schedule and by '
                       'dispatch only' % e)
    code = '\n'.join(l for l in text.split('\n') if not l.lstrip().startswith('#'))
    for script in UPSTREAM_SCRIPTS:
        if script not in code:
            out.append('it does not run %s, the job script ci.yml runs' % script)
    for m in VERSION_NUMBER.finditer(code):
        out.append('it writes the version %s: the pair is upstream\'s of the day, the pin is CMakeLists.txt\'s'
                   % m.group(0))
    return out


def check_upstream(root, out):
    if not os.path.isfile(os.path.join(root, UPSTREAM_WORKFLOW)):
        out.append('%s: upstream: missing (the scheduled job against the next pair of MLX and mlx-c)' % UPSTREAM_WORKFLOW)
        return out
    text = read(root, UPSTREAM_WORKFLOW)
    # the self-test, on every run: the file with a push: trigger planted in its on: block must fail
    planted = re.sub(r'^(on:[ \t]*)$', r'\1\n  push:', text, count=1, flags=re.M)
    if planted == text or not any(' push,' in f for f in upstream_findings(planted)):
        out.append('%s: upstream: self-test: a push: trigger planted in the on: block was not found' % UPSTREAM_WORKFLOW)
    for f in upstream_findings(text):
        out.append('%s: upstream: %s' % (UPSTREAM_WORKFLOW, f))
    return out


def shell_code_lines(text):
    """the lines of a shell script that the shell reads as its own, as (number, code): comments are cut and the
    body of a here-document with a quoted delimiter (another language's text, never expanded) is left out"""
    lines = []
    until = None
    for n, line in enumerate(text.split('\n'), 1):
        if until is not None:
            if line.strip() == until:
                until = None
            continue
        code = re.sub(r'(^|\s)#.*', '', line)
        m = SHELL_HEREDOC.search(code)
        if m:
            until = m.group(2)
        lines.append((n, code))
    return lines


def shell_value(code, pos):
    """the word of an assignment's value that starts at pos: to the first blank or separator outside quotes and
    substitutions"""
    quoted = single = False
    depth = 0
    k = pos
    while k < len(code):
        c = code[k]
        if single:
            single = c != "'"
        elif c == '\\':
            k += 1
        elif c == '"':
            quoted = not quoted
        elif c == "'" and not quoted:
            single = True
        elif c in '({':
            depth += 1
        elif c in ')}':
            if depth == 0 and not quoted:
                break
            depth -= 1
        elif c in ' \t;&|' and not quoted and depth == 0:
            break
        k += 1
    return code[pos:k]


def shell_own_names(text):
    """the capital names a shell script sets itself, anywhere: by an assignment, for, local or read"""
    names = set()
    for _, code in shell_code_lines(text):
        names.update(m.group(1) for m in SHELL_ASSIGN.finditer(code))
        for m in SHELL_DECLARE.finditer(code):
            names.update(re.findall(r'\b[A-Z][A-Z0-9_]*\b', m.group(1)))
    return names


def shell_first_uses(text, sourced=None):
    """the capital names a shell script takes from its caller's environment, as (line, name), once each: a name
    whose first use is not a plain assignment, one assigned from its own default (NAME="${NAME:-x}") and one
    expanded with an empty default (${NAME:-}). A name set by for, local or read is the script's, and so is one
    that a script it sources sets (sourced(basename) gives that script's text, or None). A function's body runs
    when the function is called, not where it stands: a use in it is a read only of a name the script sets
    nowhere"""
    lines = shell_code_lines(text)
    own = shell_own_names(text)
    for _, code in lines:
        for m in SHELL_SOURCE.finditer(code):
            other = sourced(m.group(1)) if sourced else None
            if other is not None:
                own |= shell_own_names(other)
    seen = set()
    taken = []
    found = set()
    body = None
    for n, code in lines:
        inside = body is not None
        m = SHELL_FUNCTION.match(code)
        if m and body is None:
            inside = True
            if not m.group(2).rstrip().endswith('}'):
                body = m.group(1)
        elif body is not None and code.rstrip() == body + '}':
            body = None
        events = [(k.start(1), 1, k.group(1), shell_value(code, k.end())) for k in SHELL_ASSIGN.finditer(code)]
        events += [(k.start(1), 2, k.group(1), '') for k in SHELL_USE.finditer(code)]
        for k in SHELL_DECLARE.finditer(code):
            events += [(k.start(1), 0, name, '') for name in re.findall(r'\b[A-Z][A-Z0-9_]*\b', k.group(1))]
        for k in SHELL_SOURCE.finditer(code):
            other = sourced(k.group(1)) if sourced else None
            if other is not None:
                events += [(k.start(1), 0, name, '') for name in sorted(shell_own_names(other))]
        for _, kind, name, value in sorted(events):
            first = name not in seen
            if kind == 2:
                reads = name not in own if inside else first
            else:
                seen.add(name)
                if kind == 0:
                    reads = False
                elif first and not inside:
                    reads = bool(re.search(r'\$\{?%s\b' % name, value))
                else:
                    reads = bool(re.search(r'\$\{%s:?[-=]' % name, value))
            if reads and name not in found:
                found.add(name)
                taken.append((n, name))
        for k in SHELL_UNSET_READ.finditer(code):
            if k.group(1) not in found:
                found.add(k.group(1))
                taken.append((n, k.group(1)))
    return taken


def shell_scripts(root):
    """the checkout's shell scripts: the root's and those under scripts/"""
    rels = sorted(f for f in os.listdir(root) if f.endswith('.sh'))
    for d, dirs, files in os.walk(os.path.join(root, 'scripts')):
        dirs.sort()
        rels += sorted(os.path.relpath(os.path.join(d, f), root).replace(os.sep, '/') for f in files
                       if f.endswith('.sh'))
    return rels


def check_scriptargs(root, out):
    rels = shell_scripts(root)
    for rel in sorted(set(SCRIPT_ARGUMENTS) - set(rels)):
        out.append('%s: scriptargs: listed in SCRIPT_ARGUMENTS and not a script of the tree (delete the entry)' % rel)
    for rel in rels:
        others = SCRIPT_ARGUMENTS.get(rel, {})

        def sourced(name, rel=rel):
            for d in (os.path.dirname(rel), 'scripts'):
                if os.path.isfile(os.path.join(root, d, name)):
                    return read(root, os.path.join(d, name))
            return None
        taken = shell_first_uses(read(root, rel), sourced)
        for n, name in taken:
            if name not in others and name not in SCRIPT_SHELL_NAMES:
                out.append("%s:%d: scriptargs: %s is read from the environment (a setting of the script is an "
                           "argument, key=value; a variable of someone else's is listed in SCRIPT_ARGUMENTS with "
                           "its owner)" % (rel, n, name))
        for name in sorted(set(others) - set(name for _, name in taken)):
            out.append('%s: scriptargs: %s is listed in SCRIPT_ARGUMENTS and the script no longer reads it '
                       '(delete the entry)' % (rel, name))
    return out


def version_tuple(text):
    return tuple(int(x) for x in re.findall(r'\d+', text)[:3])


def mlxc_version(root, header_dir):
    """the mlx-c release of a header directory: Homebrew's Cellar path, the package config beside the headers, or
    the build's record (build/gen/mlxf_build_info.inc); None if none says"""
    real = os.path.realpath(header_dir) if header_dir else ''
    m = re.search(r'/mlx-c/(\d+\.\d+\.\d+)/', real + '/')
    if m:
        return m.group(1)
    if header_dir:
        prefix = os.path.dirname(os.path.dirname(os.path.dirname(real)))
        for sub in ('share', 'lib'):
            cdir = os.path.join(prefix, sub, 'cmake')
            for d in (sorted(os.listdir(cdir)) if os.path.isdir(cdir) else []):
                for f in (sorted(os.listdir(os.path.join(cdir, d))) if d.upper().startswith('MLXC') else []):
                    if f.endswith('ConfigVersion.cmake'):
                        m = re.search(r'PACKAGE_VERSION\s+"([\d.]+)"', read(os.path.join(cdir, d), f))
                        if m:
                            return m.group(1)
    info = os.path.join(root, 'build', 'gen', 'mlxf_build_info.inc')
    if os.path.isfile(info):
        m = re.search(r'BUILD_INFO_MLXC\s*=\s*"([\d.]+)"', read(root, 'build/gen/mlxf_build_info.inc'))
        if m:
            return m.group(1)
    return None


def mlxc_prototypes(root):
    """the mlx-c function names of the linked headers, and where they came from; (None, None) if none found"""
    path = os.path.join(root, 'scripts', 'list_mlxc_prototypes.py')
    namespace = {'__name__': 'list_mlxc_prototypes'}
    with open(path, encoding='utf-8') as h:
        exec(compile(h.read(), path, 'exec'), namespace)
    cands = []
    if os.environ.get('MLXC_ROOT'):
        cands += [os.path.join(os.environ['MLXC_ROOT'], 'include'), os.environ['MLXC_ROOT']]
    # the configure's search (cmake/Dependencies.cmake), in its order. A prefix counts only with mlx-c's own
    # directory, mlx/c, under its include/: a system include directory holds other packages' headers
    cands += [os.path.join(c, 'mlx', 'c') for c in (
        os.path.join(root, '.deps', 'install', 'include'), os.path.join(root, '.deps', 'install-cuda', 'include'),
        '/opt/homebrew/include', '/usr/local/include', os.path.join(root, '.deps', 'install-cpu', 'include'))]
    for cand in cands:
        d = namespace['header_dir'](cand) if os.path.isdir(cand) else None
        if d:
            names = set()
            for h in sorted(os.listdir(d)):
                if h.endswith('.h'):
                    names |= set(namespace['names_of'](read(d, h)))
            return names, d
    listed = os.path.join(root, 'build', 'gen', 'mlxc_prototypes.txt')
    if os.path.isfile(listed):
        return set(read(root, 'build/gen/mlxc_prototypes.txt').split()), 'build/gen/mlxc_prototypes.txt'
    return None, None


def mlxc_calls(root, files):
    """the mlx-c functions the library calls through the generated layer (mlxc_<x>, mlxc_internal_<x>)"""
    called = set()
    for rel in files:
        if not (rel.startswith(CORE) or rel.startswith(DEFS)) or rel.endswith('_tester.f90'):
            continue
        for n in re.findall(r'\bmlxc_(\w+)', '\n'.join(code_of(l) for l in read(root, rel).split('\n')), re.I):
            n = n.lower()
            called.add('_mlx_' + n[len('internal_'):] if n.startswith('internal_') else 'mlx_' + n)
    return called


def closed_parity_phases(root):
    """the phases whose Progress entry in the parity plan says complete"""
    if not os.path.isfile(os.path.join(root, PARITY_PLAN)):
        return set()
    text = read(root, PARITY_PLAN)
    progress = text.split('\n## Progress', 1)[1] if '\n## Progress' in text else ''
    return {int(m.group(1)) for m in re.finditer(r'^### Phase (\d+)\b[^\n]*\bcomplete\b', progress, re.M | re.I)}


def check_parity(root, files, api, out):
    rel = PARITY_LEDGER
    if not os.path.isfile(os.path.join(root, rel)):
        out.append('%s: parity: the ledger is missing' % rel)
        return
    entries, pending = {}, 0
    closed = closed_parity_phases(root)
    for k, line in enumerate(read(root, rel).split('\n'), 1):
        if not line.strip() or line.lstrip().startswith('#'):
            continue
        f = line.split(None, 2)
        name, cls, rest = f[0], (f[1] if len(f) > 1 else ''), (f[2].strip() if len(f) > 2 else '')
        if name in entries:
            out.append('%s:%d: parity: %s listed twice' % (rel, k, name))
        if cls not in PARITY_CLASSES:
            out.append('%s:%d: parity: %s: unknown class %r' % (rel, k, name, cls))
            continue
        if cls == 'pending':
            pending += 1
            ph = rest.split(None, 1)
            if not ph or not ph[0].isdigit() or int(ph[0]) not in PARITY_PHASES or len(ph) < 2:
                out.append('%s:%d: parity: %s: a pending line names a phase (1 to 8) and the planned Fortran name'
                           % (rel, k, name))
            elif int(ph[0]) in closed:
                out.append('%s:%d: parity: %s is pending in Phase %s, which the plan\'s Progress has closed'
                           % (rel, k, name, ph[0]))
        elif cls in ('public', 'excluded') and not rest:
            out.append('%s:%d: parity: %s: a %s line names %s' % (rel, k, name, cls,
                       'its Fortran name' if cls == 'public' else 'the reason'))
        elif cls == 'public':
            fname = rest.split()[0].lower()
            owner = fname.split('%', 1)[0]
            if owner not in api:
                out.append('%s:%d: parity: %s: %s is not a public name of %s' % (rel, k, name, owner, USER_MODULE))
        entries[name] = (k, cls)
    protos, source = mlxc_prototypes(root)
    if protos is None:
        print('check_rules: parity: no mlx-c headers or prototype list found; the ledger\'s names were not compared')
    else:
        found = mlxc_version(root, None if source.endswith('.txt') else source)
        newer = found is not None and version_tuple(found) > version_tuple(PARITY_MLXC_VERSION)
        if found is not None and version_tuple(found) < version_tuple(PARITY_MLXC_VERSION):
            out.append('%s: parity: mlx-c %s at %s is older than %s, the minimum the ledger lists'
                       % (rel, found, source, PARITY_MLXC_VERSION))
        else:
            diffs = ['%s: parity: %s (in %s) has no ledger line' % (rel, n, source)
                     for n in sorted(protos - set(entries))]
            diffs += ['%s:%d: parity: %s is not an mlx-c function of %s' % (rel, entries[n][0], n, source)
                      for n in sorted(set(entries) - protos) if entries[n][1] != 'backport']
            if newer:
                for d in diffs:
                    print('check_rules: warning (mlx-c %s, newer than the ledger\'s %s): %s'
                          % (found, PARITY_MLXC_VERSION, d))
            else:
                out.extend(diffs)
    called = mlxc_calls(root, files)
    for n, (k, cls) in sorted(entries.items()):
        if n in called and cls not in ('public', 'plumbing'):
            out.append('%s:%d: parity: %s is called by the library but classed %s (public or plumbing)'
                       % (rel, k, n, cls))
        elif n not in called and cls in ('public', 'plumbing'):
            out.append('%s:%d: parity: %s is classed %s but the library does not call it' % (rel, k, n, cls))
    if pending > PARITY_PENDING:
        out.append('%s: parity: %d pending lines, PARITY_PENDING allows %d (the count may only shrink)'
                   % (rel, pending, PARITY_PENDING))
    elif pending < PARITY_PENDING:
        out.append('%s: parity: %d pending lines, below PARITY_PENDING %d - lower it in scripts/check_rules.py'
                   % (rel, pending, PARITY_PENDING))


def toy_module(lines):
    """(name, is_submodule) of the toy module a file belongs to: its module, or the ancestor of its submodule;
    ('', False) when it is not one"""
    for s in statements(lines):
        m = re.match(r'^submodule\s*\(\s*(\w+)', s, re.I)
        if m:
            name = m.group(1).lower()
            return (name, True) if name.startswith(TOY_PREFIX) else ('', False)
        m = re.match(r'^module\s+(\w+)$', s, re.I)
        if m:
            name = m.group(1).lower()
            return (name, False) if name.startswith(TOY_PREFIX) else ('', False)
    return ('', False)


def split_names(text):
    return [n.strip().lower() for n in text.split(',') if n.strip()]


def toy_surface(lines):
    """the public types of a module and their public bindings: {type: {binding: implementing procedure}}"""
    types, default_public, listed_public, listed_private = {}, True, set(), set()
    cur, in_bindings, bindings_private, type_public, depth = None, False, False, {}, 0
    for s in statements(lines):
        low = s.lower()
        if cur is None:
            if re.match(r'^contains\b', low):
                break
            if re.match(r'^(abstract\s+)?interface\b', low):
                depth += 1
                continue
            if re.match(r'^end\s*interface\b', low):
                depth -= 1
                continue
            if depth:
                continue
            m = re.match(r'^type\s*((?:,\s*[\w()]+\s*)*)(?:::)?\s*(\w+)$', low)
            if m and not low.startswith('type('):
                cur = m.group(2)
                attrs = split_names(m.group(1))
                type_public[cur] = True if 'public' in attrs else False if 'private' in attrs else None
                types[cur] = {}
                in_bindings = bindings_private = False
            elif low == 'private':
                default_public = False
            elif re.match(r'^public\s*::', low):
                listed_public.update(split_names(low.split('::', 1)[1]))
            elif re.match(r'^private\s*::', low):
                listed_private.update(split_names(low.split('::', 1)[1]))
            continue
        if re.match(r'^end\s*type\b', low):
            cur = None
        elif low == 'contains':
            in_bindings = True
        elif in_bindings and low == 'private':
            bindings_private = True
        elif in_bindings:
            m = re.match(r'^(procedure|generic)\s*(?:\([^)]*\)\s*)?((?:,\s*[\w()]+\s*)*)::\s*(.*)$', low)
            if not m:
                continue
            attrs = split_names(m.group(2))
            private = 'private' in attrs or (bindings_private and 'public' not in attrs)
            if private:
                continue
            if m.group(1) == 'generic':
                types[cur][m.group(3).split('=>')[0].strip()] = ''
                continue
            for item in split_names(m.group(3)):
                name, _, impl = [x.strip() for x in item.partition('=>')]
                types[cur][name] = impl or name
    out = {}
    for t, bindings in types.items():
        public = type_public[t]
        if public is None:
            public = t in listed_public or (default_public and t not in listed_private)
        if public:
            out[t] = bindings
    return out


def toy_procedures(lines):
    """the public module procedures of a toy module: the names of its public statements that are not its types"""
    types, listed_public, depth = set(), set(), 0
    for s in statements(lines):
        low = s.lower()
        if re.match(r'^contains\b', low):
            break
        if re.match(r'^(abstract\s+)?interface\b', low):
            depth += 1
            continue
        if re.match(r'^end\s*interface\b', low):
            depth -= 1
            continue
        if depth:
            continue
        m = re.match(r'^type\s*((?:,\s*[\w()]+\s*)*)(?:::)?\s*(\w+)$', low)
        if m and not low.startswith('type('):
            types.add(m.group(2))
        elif re.match(r'^public\s*::', low):
            listed_public.update(split_names(low.split('::', 1)[1]))
    return sorted(listed_public - types)


def read_mirror(root, out):
    """the ledger's lines: {(toy module, toy name): (line number, 'mirrored' or 'addition', SIMPLE's module, SIMPLE's
    name or the reason)}; None when there is no ledger"""
    rel = MIRROR_LEDGER
    if not os.path.isfile(os.path.join(root, rel)):
        return None
    entries, has_commit = {}, False
    # the modules the seam ledger classes as device (rule seam reports the ledger's own defects)
    device = set(stem for stem, (k, cls) in (read_seam(root, []) or {}).items() if cls == 'device')
    for k, raw in enumerate(read(root, rel).split('\n'), 1):
        line = raw.strip()
        if line.startswith('#'):
            has_commit = has_commit or bool(MIRROR_COMMIT.match(line))
            continue
        if not line:
            continue
        words = line.split()
        if len(words) < 3:
            out.append('%s:%d: mirror: a line is `<toy module> <name> <SIMPLE module> <name>` or '
                       '`<toy module> <name> addition <reason>`' % (rel, k))
            continue
        key = (words[0].lower(), words[1].lower())
        if key in entries:
            out.append('%s:%d: mirror: %s %s listed twice' % (rel, k, words[0], words[1]))
            continue
        if words[2].lower() == 'addition':
            if len(words) < 4:
                out.append('%s:%d: mirror: %s %s is an addition without a reason' % (rel, k, words[0], words[1]))
            entries[key] = (k, 'addition', '', ' '.join(words[3:]))
            continue
        if len(words) != 4:
            out.append('%s:%d: mirror: a mirrored line is `<toy module> <name> <SIMPLE module> <name>`' % (rel, k))
            continue
        entries[key] = (k, 'mirrored', words[2].lower(), words[3].lower())
        if key[1] != words[3].lower():
            out.append('%s:%d: mirror: %s is listed as mirroring %s: a mirrored name is SIMPLE\'s'
                       % (rel, k, words[1], words[3]))
        stem = key[0][len(TOY_PREFIX):] if key[0].startswith(TOY_PREFIX) else None
        beside = stem is not None and words[2].lower() == SIMPLE_PREFIX + stem
        if not beside and stem is not None and stem.endswith(SEAM_SUFFIX) and key[0] in device:
            beside = words[2].lower() == SIMPLE_PREFIX + stem[:-len(SEAM_SUFFIX)]
        if not beside:
            out.append('%s:%d: mirror: %s is listed beside %s: the module of a mirrored name is %s<stem> beside '
                       '%s<stem> (%s<stem>%s only when %s classes that module as device)'
                       % (rel, k, words[0], words[2], TOY_PREFIX, SIMPLE_PREFIX, TOY_PREFIX, SEAM_SUFFIX,
                          SEAM_LEDGER))
    if not has_commit:
        out.append('%s: mirror: the header does not record the SIMPLE commit that was read '
                   '(`# ... SIMPLE commit <hash>`)' % rel)
    return entries


def check_mirror(root, files, out):
    """the mirror ledger against the toy modules; returns {toy module: the procedures that keep SIMPLE's dummy
    list}, for rule arity"""
    surfaces = {}
    for rel in files:
        if not rel.startswith(TOY_DIR):
            continue
        lines = read(root, rel).split('\n')
        name, is_sub = toy_module(lines)
        if name and not is_sub:
            procedures = [] if name.endswith('_tester') else toy_procedures(lines)
            surfaces[name] = (rel, toy_surface(lines), procedures)
    entries = read_mirror(root, out)
    if entries is None:
        if surfaces:
            out.append('%s: mirror: the ledger is missing, and %d toy module(s) exist' % (MIRROR_LEDGER, len(surfaces)))
        return {}
    known, exempt = set(), {}
    for module, (rel, types, procedures) in sorted(surfaces.items()):
        names = [(p, p) for p in procedures]
        for t, bindings in sorted(types.items()):
            names += [(t, '')] + [('%s%%%s' % (t, b), i) for b, i in sorted(bindings.items())]
        for name, impl in names:
            known.add((module, name))
            if (module, name) not in entries:
                out.append('%s: mirror: %s of %s has no line in %s' % (rel, name, module, MIRROR_LEDGER))
            elif entries[(module, name)][1] == 'mirrored' and impl:
                exempt.setdefault(module, set()).add(impl)
    for (module, name), entry in sorted(entries.items(), key=lambda e: e[1][0]):
        if (module, name) not in known:
            out.append('%s:%d: mirror: %s %s is not a public type, binding or procedure of a toy module'
                       % (MIRROR_LEDGER, entry[0], module, name))
    return exempt


USE_ANY = re.compile(r'^\s*use\s*(?:,\s*intrinsic\s*::\s*|\s+)(\w+)', re.I)
IFDEF = re.compile(r'^\s*#\s*(ifdef|ifndef|if)\b\s*(.*)$')
PP_ELSE = re.compile(r'^\s*#\s*(else|elif)\b')
PP_ENDIF = re.compile(r'^\s*#\s*endif\b')


def read_seam(root, out):
    """the seam ledger: {stem: (line number, class)}; None when there is no ledger"""
    rel = SEAM_LEDGER
    if not os.path.isfile(os.path.join(root, rel)):
        return None
    entries = {}
    for k, raw in enumerate(read(root, rel).split('\n'), 1):
        line = raw.strip()
        if not line or line.startswith('#'):
            continue
        words = line.split()
        if len(words) != 2 or words[1] not in SEAM_CLASSES:
            out.append('%s:%d: seam: a line is `<file stem> <class>`, the class one of %s'
                       % (rel, k, ', '.join(SEAM_CLASSES)))
            continue
        if words[0] in entries:
            out.append('%s:%d: seam: %s listed twice' % (rel, k, words[0]))
            continue
        entries[words[0]] = (k, words[1])
    return entries


def seam_imports(lines):
    """(line number, module, inside the USE_MLX branch) of every use statement of a file, and the preprocessor
    conditionals it opens: [(line number, its condition)]"""
    uses, opens, branch = [], [], []
    for k, raw in enumerate(lines, 1):
        m = IFDEF.match(raw)
        if m:
            opens.append((k, m.group(2).strip()))
            branch.append(m.group(1) == 'ifdef' and m.group(2).strip() == SEAM_DEFINE)
            continue
        if PP_ELSE.match(raw):
            if branch:
                branch[-1] = False
            continue
        if PP_ENDIF.match(raw):
            if branch:
                branch.pop()
            continue
        m = USE_ANY.match(code_of(raw))
        if m:
            uses.append((k, m.group(1).lower(), bool(branch) and all(branch)))
    return uses, opens


def check_seam(root, files, out):
    toys = {}
    for rel in files:
        stem = os.path.basename(rel)[:-len('.f90')]
        if rel.startswith(TOY_DIR) and stem.startswith(TOY_PREFIX) and not stem.endswith('_tester') \
                and '_tester_' not in stem:
            toys[stem] = rel
    entries = read_seam(root, out)
    if entries is None:
        if toys:
            out.append('%s: seam: the ledger is missing, and %d toy file(s) exist' % (SEAM_LEDGER, len(toys)))
        return out
    for stem, rel in sorted(toys.items()):
        if stem not in entries:
            out.append('%s: seam: no line in %s (its class: %s)' % (rel, SEAM_LEDGER, ', '.join(SEAM_CLASSES)))
    for stem, (k, cls) in sorted(entries.items(), key=lambda e: e[1][0]):
        if stem not in toys:
            out.append('%s:%d: seam: %s names no toy file of %s' % (SEAM_LEDGER, k, stem, TOY_DIR))
    device = set(stem for stem, (k, cls) in entries.items() if cls == 'device')
    host = set(stem for stem, (k, cls) in entries.items() if cls in ('host', 'glue')) - {SEAM_OPAQUE}

    def mlx_name(module):
        return module == 'mlxf' or bool(GENERATED_C.match(module)) or module in device

    for stem, rel in sorted(toys.items()):
        cls = entries.get(stem, (0, 'pending'))[1]
        lines = read(root, rel).split('\n')
        uses, opens = seam_imports(lines)
        if cls == 'host':
            for k, module, inside in uses:
                if mlx_name(module):
                    out.append('%s:%d: seam: a host file imports %s: it must compile without the library (the '
                               'import belongs to its glue submodule)' % (rel, k, module))
            for k, raw in enumerate(lines, 1):
                if re.search(r'\b%s\b' % SEAM_DEFINE, raw if raw.lstrip().startswith('#') else code_of(raw)):
                    out.append('%s:%d: seam: a host file names %s: the definition appears in glue files only'
                               % (rel, k, SEAM_DEFINE))
        elif cls == 'glue':
            first = next((s for s in statements(lines)), '')
            if not re.match(r'^submodule\s*\(', first, re.I) or not stem.endswith(SEAM_SUFFIX):
                out.append('%s: seam: a glue file is a submodule of its class named <unit>%s' % (rel, SEAM_SUFFIX))
            if len(opens) != 1 or opens[0][1] != SEAM_DEFINE:
                out.append('%s: seam: a glue file has one #ifdef %s, with its stubs under #else (%d conditional(s) '
                           'found)' % (rel, SEAM_DEFINE, len(opens)))
            for k, module, inside in uses:
                if mlx_name(module) and not inside:
                    out.append('%s:%d: seam: a glue file imports %s outside its #ifdef %s branch'
                               % (rel, k, module, SEAM_DEFINE))
        elif cls == 'device':
            for k, module, inside in uses:
                if module in host and stem != module + SEAM_SUFFIX:
                    out.append('%s:%d: seam: a device file imports %s, a host module of a toy class: the device '
                               'knows nothing of the class that uses it' % (rel, k, module))
    pending = sum(1 for stem, (k, cls) in entries.items() if cls == 'pending')
    if pending > SEAM_PENDING:
        out.append('%s: seam: %d pending lines, SEAM_PENDING allows %d (the count may only shrink)'
                   % (SEAM_LEDGER, pending, SEAM_PENDING))
    elif pending < SEAM_PENDING:
        out.append('%s: seam: %d pending lines, below SEAM_PENDING %d - lower it in scripts/check_rules.py'
                   % (SEAM_LEDGER, pending, SEAM_PENDING))
    return out


KC_PRAGMA = re.compile(r'#pragma\s+clang\s+fp\s+contract\s*\(\s*off\s*\)')
KC_ASSIGN = re.compile(r'%cuda_source\s*=\s*(.+)$', re.I)
KC_NAMES = re.compile(r'^\w+(\s*//\s*\w+)*$')
KC_CONST = re.compile(r'^\s*character\s*\([^)]*\)\s*,\s*parameter\s*::\s*(\w+)\s*=', re.I)
KC_PIECE = re.compile(r"'((?:[^']|'')*)'")
KC_INTEGER = re.compile(r'^\s*(for\s*\(\s*)?(const\s+)?(unsigned\s+int|uint|int)\b')
KC_ADD = re.compile(r'[+-]')
KC_EXPONENT = re.compile(r'(\d[eE])[+-](?=\d)')


def kernel_constants(lines):
    """the character constants of a file: name -> its text, the string pieces of its statement joined"""
    out, name = {}, None
    for line in lines:
        m = KC_CONST.match(line)
        if m:
            name = m.group(1).upper()
            out[name] = ''
        if name is None:
            continue
        code = raw_code(line)
        out[name] += ''.join(p.replace("''", "'") for p in KC_PIECE.findall(code))
        if 'NL' in KC_PIECE.sub('', code).upper().replace('PARAMETER', ''):
            out[name] += '\n'
        if not code.rstrip().endswith('&'):
            name = None
    return out


def contracted(statement):
    """True when one expression of a C statement holds a plain multiply and an add or subtract side by side. A
    parenthesis is read on its own and stands in its parent as a sum (S), a product (P*P) or a value (V); a call's
    arguments are read one by one and the call stands as a value"""
    text, depth = [], 0
    for c in statement:                      # the contents of [...] are index arithmetic
        if c == '[':
            depth += 1
        elif c == ']':
            depth -= 1
        elif depth == 0:
            text.append(c)
    text = KC_EXPONENT.sub(r'\1', ''.join(text)).replace('++', '').replace('--', '').replace('->', '')

    def kind(group):
        mul, add = '*' in group, bool(KC_ADD.search(group))
        return 'bad' if mul and add else 'S' if add else 'P*P' if mul else 'V'

    stack, bad = [['', False]], False        # each entry: the group's text, and whether it is a call's arguments
    for c in text:
        if c == '(':
            stack.append(['', bool(re.search(r'\w\s*$', stack[-1][0]))])
        elif c == ')':
            if len(stack) == 1:              # the statement was cut inside a parenthesis: what follows stands alone
                bad = bad or kind(stack[0][0]) == 'bad'
                stack[0][0] = ''
                continue
            group, call = stack.pop()
            bad = bad or kind(group) == 'bad'
            stack[-1][0] += 'V' if call else kind(group).replace('bad', 'V')
        elif c == ',' and stack[-1][1]:
            bad = bad or kind(stack[-1][0]) == 'bad'
            stack[-1][0] = ''
        else:
            stack[-1][0] += c
    return bad or any(kind(g) == 'bad' for g, _ in stack)


def check_kcontract(rel, lines, out):
    if not any(KC_PRAGMA.search(l) for l in lines):
        return
    consts = kernel_constants(lines)
    for k, line in enumerate(lines, 1):
        m = KC_ASSIGN.search(raw_code(line))
        if not m:
            continue
        rhs = m.group(1).strip()
        if not KC_NAMES.match(rhs) or any(n.strip().upper() not in consts for n in rhs.split('//')):
            out.append('%s:%d: kcontract: the Metal source turns contraction off; the CUDA source is built from '
                       'named character constants of this file, so that it can be read' % (rel, k))
            continue
        for name in (n.strip().upper() for n in rhs.split('//')):
            for stmt in re.split(r'[;{}\n]', consts[name]):
                if KC_INTEGER.match(stmt) or not contracted(stmt):
                    continue
                out.append('%s: kcontract: %s: a plain multiply beside an add or subtract, which NVRTC fuses '
                           '(write __fmul_rn(a, b)): %s' % (rel, name, stmt.strip()))


ERRCLASS_CALL = re.compile(r'\bcall\s+mlxf_report\s*\(', re.I)
ERRCLASS_MEMBER = re.compile(r'^\s*MLX_ERROR_CLASSES\s*%\s*(mlx|argument|memory|unsupported|file|callback)\s*$', re.I)


def errclass_findings(rel, lines):
    """the calls of mlxf_report in lines whose third argument is not a class of MLX_ERROR_CLASSES"""
    found = []
    for start, stmt in logical_lines([code_of(l) for l in lines]):
        for m in ERRCLASS_CALL.finditer(stmt):
            args, depth, cur = [], 0, ''
            for c in stmt[m.end():]:
                if c == '(':
                    depth += 1
                elif c == ')':
                    if depth == 0:
                        break
                    depth -= 1
                elif c == ',' and depth == 0:
                    args.append(cur)
                    cur = ''
                    continue
                cur += c
            args.append(cur)
            if len(args) < 3 or '=' in args[2] or not ERRCLASS_MEMBER.match(args[2]):
                found.append('%s:%d: errclass: a call of mlxf_report names no class of MLX_ERROR_CLASSES as its '
                             'third argument (mlx, argument, memory, unsupported, file or callback)' % (rel, start))
    return found


APIEX_BEGIN = re.compile(r'^\s*!@example\b\s*(\S*)')
APIEX_END = re.compile(r'^\s*!@endexample\b')
APIEX_ASSERT = re.compile(r'\bassert_\w+\s*\(', re.I)
APIEX_TESTLIB = re.compile(r'^\s*use\s+(mlxf_test_\w+)\s*,\s*only\s*:(.*)$', re.I)
APIEX_REGISTRY = 'src/test/framework/mlxf_test_registry.f90'
# the public names that keep an example in the reference (a floor: it may only grow)
EXAMPLE_FLOOR = ('mlx_slice', 'mlx_slice_update', 'mlx_take', 'mlx_take_along_dim', 'mlx_gather', 'mlx_scatter_add',
                 'reshape', 'transpose', 'mlx_permute', 'matmul', 'mlx_einsum', 'mlx_tensordot', 'mlx_concatenate',
                 'mlx_stack', 'mlx_split', 'mlx_meshgrid', 'mlx_tril', 'mlx_diag', 'maxloc', 'mlx_argsort',
                 'mlx_rfftn', 'mlx_fftshift', 'mlx_conv1d', 'mlx_random_categorical', 'MLX_ERROR_CLASSES',
                 'mlx_last_error_class', 'mlx_built_since_eval', 'mlx_set_build_limit', 'mlx_print',
                 'mlx_clamp_indices')


def apiex_findings(rel, lines, api, registered):
    """(the findings of rule apiex in one file, the public names it gives an example)"""
    found, named = [], []
    public = {n.lower() for n in api}
    testlib = set()
    for start, stmt in logical_lines([code_of(l) for l in lines]):
        m = APIEX_TESTLIB.match(stmt)
        if m:
            testlib |= {n.strip().lower() for n in m.group(2).split(',') if n.strip()}
    module = None
    for l in lines:
        m = re.match(r'^\s*module\s+(\w+)\s*$', l, re.I)
        if m:
            module = m.group(1).lower()
            break
    open_at, name = 0, ''
    for k, l in enumerate(lines, 1):
        b, e = APIEX_BEGIN.match(l), APIEX_END.match(l)
        if b:
            if open_at:
                found.append('%s:%d: apiex: an example starts inside the example of line %d' % (rel, k, open_at))
            open_at, name = k, b.group(1)
            if not rel.endswith('_tester.f90') or module not in registered:
                found.append('%s:%d: apiex: an example outside a tester the test registry runs' % (rel, k))
            if name.lower() not in public:
                found.append('%s:%d: apiex: the example names %r, not a public name of mlxf' % (rel, k, name))
            else:
                named.append(name)
        elif e:
            if not open_at:
                found.append('%s:%d: apiex: an end of an example without its start' % (rel, k))
            open_at = 0
        elif open_at:
            c = code_of(l)
            if APIEX_ASSERT.search(c):
                found.append('%s:%d: apiex: an assertion inside the example of %s (it follows the region)'
                             % (rel, k, name))
            used = {w.lower() for w in re.findall(r'[A-Za-z_]\w*', c)} & testlib
            if used:
                found.append('%s:%d: apiex: the example of %s uses the test library (%s)'
                             % (rel, k, name, ', '.join(sorted(used))))
    if open_at:
        found.append('%s:%d: apiex: the example of %s has no !@endexample' % (rel, open_at, name))
    return found, named


def check_apiex(root, files, api, out):
    registered = {m.lower() for m in re.findall(r'^use\s+(\w+_tester)\s*,', read(root, APIEX_REGISTRY), re.M | re.I)}
    named = set()
    for rel in files:
        text = read(root, rel)
        if '!@example' not in text and '!@endexample' not in text:
            continue
        f, n = apiex_findings(rel, text.split('\n'), api, registered)
        out.extend(f)
        named |= {x.lower() for x in n}
    for n in EXAMPLE_FLOOR:
        if n.lower() not in named:
            out.append('scripts/check_rules.py: apiex: %s is in EXAMPLE_FLOOR and no tester gives it an example' % n)
    # the self-test, on every run: a region left open, one naming no public name, one holding an assertion
    head = ['module mlxf_planted_tester', 'use mlxf_test_utils, only: assert_true']
    plants = (head + ['        !@example mlx_slice', '        r = mlx_slice(a, 1, 2, 3)'],
              head + ['        !@example mlx_no_such_name', '        r = a', '        !@endexample'],
              head + ['        !@example mlx_slice', '        call assert_true(.true., \'x\')', '        !@endexample'])
    for k, lines in enumerate(plants, 1):
        if not apiex_findings('planted_tester.f90', lines, api, {'mlxf_planted_tester'})[0]:
            out.append('scripts/check_rules.py: apiex: self-test: planted violation %d was not found' % k)
    return out


def check_errclass(root, files, out):
    for rel in files:
        if rel.startswith(('src/core/', 'src/defs/')) and not is_test_code(rel):
            out.extend(errclass_findings(rel, read(root, rel).split('\n')))
    # the self-test, on every run: a call that names no class must be found, and one that names a class must not
    planted = ["        call mlxf_report(proc, 'the planted failure', status)"]
    kept = ["        call mlxf_report(proc, 'the planted failure', &", "            &MLX_ERROR_CLASSES%file, status)"]
    if len(errclass_findings('planted.f90', planted)) != 1 or errclass_findings('kept.f90', kept):
        out.append('scripts/check_rules.py: errclass: self-test: a planted call without a class was not found, or '
                   'a call with one was refused')
    return out


def check_xfail(root, files, out):
    code = '\n'.join(raw_code(l) for l in read(root, TEST_DEFS).split('\n'))
    entries = [(a, b, int(q)) for a, b, q in XFAIL_ENTRY.findall(code)]
    if len(entries) != len(XFAIL_CONSTRUCTOR.findall(code)) or len(set(e[:2] for e in entries)) != len(entries):
        out.append("%s: xfail: every line of CUDA_EXPECTED is written expected_failure('<suite>', '<message>', "
                   "<question>), once" % TEST_DEFS)
    records = read(root, XFAIL_RECORDS)
    heads = [(int(m.group(1)), m.start()) for m in XFAIL_RECORD.finditer(records)]
    testers = [read(root, rel) for rel in files if rel.endswith('_tester.f90')]
    for suite, message, q in entries:
        name = '[%s] %s (exception %d)' % (suite, message, q)
        if XFAIL_LEDGER.get((suite, message)) != q:
            out.append('%s: xfail: %s is not in XFAIL_LEDGER: the expected failures may only shrink, and only a '
                       'defect of MLX with its versioned record enters' % (TEST_DEFS, name))
        at = [k for k, (n, _) in enumerate(heads) if n == q]
        if len(at) != 1:
            out.append('%s: xfail: %s: expected one exception %d in %s' % (TEST_DEFS, name, q, XFAIL_RECORDS))
        else:
            start = heads[at[0]][1]
            ends = [m.start() for m in re.finditer(r'(?m)^#{1,3} ', records) if m.start() > start] + [len(records)]
            record = records[start:min(ends)]
            if not re.search(r'(?m)^Local status: pending validation\.$', record):
                out.append('%s: xfail: %s: the exception is not pending validation - delete the line, or the '
                           'assertion is ours to change' % (TEST_DEFS, name))
            for field in ('Affected MLX', 'Upstream fix'):
                if not re.search(r'(?m)^' + field + r': \S', record):
                    out.append('%s: xfail: %s: the record needs %s' % (TEST_DEFS, name, field))
        if not any("'%s'" % message in t for t in testers):
            out.append('%s: xfail: %s: no tester has this message' % (TEST_DEFS, name))
    for (suite, message), q in sorted(XFAIL_LEDGER.items()):
        if (suite, message, q) not in entries:
            out.append('%s: xfail: [%s] %s (exception %d) is gone from CUDA_EXPECTED - delete its entry of '
                       'XFAIL_LEDGER in scripts/check_rules.py' % (TEST_DEFS, suite, message, q))
    for rel in files:
        if rel in (TEST_DEFS, XFAIL_USER):
            continue
        for k, line in enumerate(read(root, rel).split('\n'), 1):
            if XFAIL_NAME.search(raw_code(line)):
                out.append('%s:%d: xfail: CUDA_EXPECTED is read by the test library\'s recorder alone' % (rel, k))


def ledger_check(rule, counts, ledger, out):
    for rel, n in sorted(counts.items()):
        if rel not in ledger:
            out.append('%s: %s: %d new violation(s)' % (rel, rule, n))
        elif n > ledger[rel][0]:
            out.append('%s: %s: %d, the ledger allows %d (%s)' % (rel, rule, n, ledger[rel][0], ledger[rel][1]))
        elif n < ledger[rel][0]:
            out.append('%s: %s: %d, below the ledger\'s %d - lower the entry in scripts/check_rules.py' % (rel, rule, n, ledger[rel][0]))
    for rel, (n, why) in sorted(ledger.items()):
        if rel not in counts:
            out.append('%s: %s: clean now - delete its ledger entry in scripts/check_rules.py' % (rel, rule))


def main():
    listing = '--list' in sys.argv[1:]
    root = ROOT
    files = sources(root)
    out = []
    cbind, libc, prints, state, nanmax, publist, sizes = {}, {}, {}, {}, {}, {}, {}
    api = public_names(root)
    tree_functions = set()
    for rel in files:
        tree_functions |= exported_handle_functions(read(root, rel).split('\n'))
    # the user API is ctorcall's (and its generics named after intrinsics also take plain Fortran arguments)
    tree_functions -= api
    check_reexport_mlxc(root, out)
    mirrored = check_mirror(root, files, out)
    for rel in files:
        lines = read(root, rel).split('\n')
        codes = [code_of(l) for l in lines]
        raws = [raw_code(l) for l in lines]
        check_layout(rel, lines, out)
        check_inner_contains(rel, lines, out)
        check_ctor(rel, codes, out)
        check_cbstop(rel, lines, out)
        check_arity(rel, lines, out, mirrored.get(toy_module(lines)[0], ()) if rel.startswith(TOY_DIR) else ())
        check_ctorcall(rel, lines, api, out)
        check_ctorexpr(rel, lines, out, tree_functions)
        check_nanmax(rel, lines, out, nanmax)
        check_kcontract(rel, lines, out)
        check_ownrandom(rel, codes, out)
        n = len(publist_singles(codes))
        if n:
            publist[rel] = n
        if (rel.startswith(CORE) or rel.startswith(DEFS)) and not rel.endswith('_tester.f90'):
            n = len(lines) - (1 if lines and lines[-1] == '' else 0)
            if n > MAX_LINES:
                sizes[rel] = n
        n = sum(1 for r in raws if BIND_MLX.search(r))
        if n:
            cbind[rel] = n
        n = sum(1 for r in raws if BIND_LIBC.search(r))
        if n and rel != CORE + 'runtime/mlxf_libc.f90':
            libc[rel] = n
        if rel.startswith(CORE) and not rel.endswith('_tester.f90'):
            check_surface(rel, lines, out)
            for k, c in enumerate(codes, 1):
                if USE_MLXF.match(c):
                    out.append('%s:%d: reexport: a library module uses mlxf, the user module' % (rel, k))
            if rel not in PRINT_ALLOWED:
                n = sum(len(PRINT.findall(c)) for c in codes)
                if n:
                    prints[rel] = n
        v = module_variables(lines)
        if v:
            state[rel] = len(v)
    check_inf(root, files, out)
    check_defs(root, files, out)
    check_handles(root, files, out)
    check_entry(root, files, api, out)
    check_findpkg(root, out)
    check_mlxpin(root, out)
    check_apicompat(root, api, out)
    check_upstream(root, out)
    check_scriptargs(root, out)
    check_cmakeroot(root, out)
    check_depsroot(root, out)
    check_fortlsoff(root, out)
    check_devquery(root, files, out)
    check_devrestore(root, files, out)
    check_docex(root, out)
    check_humandocs(root, out)
    check_fftw(root, files, out)
    check_cbsig(root, out)
    check_parity(root, files, api, out)
    check_seam(root, files, out)
    check_xfail(root, files, out)
    check_errclass(root, files, out)
    check_apiex(root, files, api, out)
    ledger_check('cbind', cbind, CBIND_LEDGER, out)
    ledger_check('libc', libc, LIBC_LEDGER, out)
    ledger_check('prints', prints, PRINT_LEDGER, out)
    ledger_check('state', state, STATE_LEDGER, out)
    ledger_check('nanmax', nanmax, NANMAX_LEDGER, out)
    ledger_check('publist', publist, PUBLIST_LEDGER, out)
    ledger_check('size', sizes, SIZE_LEDGER, out)
    if listing:
        print(__doc__)
        for name, ledger in (('cbind', CBIND_LEDGER), ('libc', LIBC_LEDGER), ('prints', PRINT_LEDGER),
                             ('state', STATE_LEDGER), ('devquery', DEVQUERY_LEDGER),
                             ('devrestore', DEVRESTORE_LEDGER), ('nanmax', NANMAX_LEDGER), ('publist', PUBLIST_LEDGER), ('size', SIZE_LEDGER)):
            for rel, (n, why) in sorted(ledger.items()):
                print('ledger %-7s %-50s %3d  %s' % (name, rel, n, why))
        for (suite, message), q in sorted(XFAIL_LEDGER.items()):
            print('ledger %-7s [%s] %s: exception %d' % ('xfail', suite, message, q))
    for line in out:
        print('check_rules: ' + line, file=sys.stderr)
    if not out:
        print('check_rules: %d files, every rule holds (ledgers: cbind %d, libc %d, prints %d, state %d files)'
              % (len(files), len(CBIND_LEDGER), len(LIBC_LEDGER), len(PRINT_LEDGER), len(STATE_LEDGER)))
    return 1 if out else 0


if __name__ == '__main__':
    sys.exit(main())
