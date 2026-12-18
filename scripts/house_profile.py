"""house_profile.py -- what the shared checks of scripts/house/ need to know about mlx-fortran alone."""

PROJECT = 'mlx-fortran'
# the repository that holds the master copy of scripts/house/
MASTER_NAME = 'SIMPLE'
# the folders whose Fortran sources the shared checks read
FORTRAN_DIRS = ['src', 'test']
# more folders whose sources, scripts included, need a described <folder>.inf
DESCRIBED = ['scripts', 'AI_notes/specification/compiler_issues']
# a source whose path matches one of these is test code: it may import anything and export as it likes
TEST_CODE = [r'_tester\.f90$', r'^src/test/', r'^test/']
# folders whose modules export all they hold: constants and behaviourless types
PUBLIC_BY_DEFAULT = ['src/defs']
# labels of the record beside the shared ones that a page for people must not carry (check human_docs): the codes
# of deliverables and rulings, the case labels of the benchmarks; and the names of the notes, which are mlxf_*
HUMAN_LABELS = [('code', r'\b[KR]\d+\b'), ('case', r'\b2500_\d\b')]
HUMAN_NOTE_NAMES = True
# the prefix of the skill names, the documents whose `mlxf-...` must be skills, and names that look like one
PREFIX = 'mlxf'
ROUTING = ['CLAUDE.md', 'AGENTS.md', 'CONTRIBUTING.md', '.github']
NOT_SKILLS = []
# the checks of this repository alone that run behind the shared driver: none, scripts/check_tree.sh runs them
LOCAL = []
ON_REQUEST = []

# the import tiers, bottom to top: (name, what it holds, its folders)
TIERS = [
    ('foundation', 'constants, the error state, the handle registry, the C library',
     ['src/defs', 'src/core/runtime']),
    ('primitives', 'the array handle: lifetime, transfer, evaluation', ['src/core/array']),
    ('methods', 'what is computed on arrays',
     ['src/core/ops', 'src/core/linalg', 'src/core/fft', 'src/core/random', 'src/core/fast', 'src/core/io',
      'src/core/distributed']),
    ('closures', 'what takes a user procedure: transforms and compiled functions',
     ['src/core/transforms', 'src/core/compile']),
    ('user module', 'mlxf, the one module a user imports', ['src/core']),
]
UMBRELLAS = ''

# module -> (tier, reason): a module whose place in the tiers is not its folder's
MODULES = {}

# (importing module, imported module) -> what removes the import
FROZEN = {}
