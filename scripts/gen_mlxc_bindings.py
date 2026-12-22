#!/usr/bin/env python3
"""gen_mlxc_bindings.py -- the private bind(c) layer of mlx-fortran, generated from the mlx-c headers linked.

usage: scripts/gen_mlxc_bindings.py <dir holding mlx/c/*.h> <output dir> [--expect LIST] [--list-outputs]
                                   [--signatures LEDGER]
       scripts/gen_mlxc_bindings.py <dir holding mlx/c/*.h> <output dir> --probe <probe header>

Writes into <output dir>:
  mlxf_c_types.f90       every handle type of mlx-c as `type, bind(c) :: mlxc_<x>` holding one
                         `type(c_ptr) :: ctx`; the other structs (the mlx_optional_* value pairs) as bind(c)
                         types; the enumerators as named integer(c_int) constants MLXC_<X>. One module, because
                         the headers' types refer to each other in a cycle (stream.h uses vector.h's
                         mlx_vector_stream, vector.h uses stream.h's mlx_stream).
  mlxf_c_<header>.f90    per header with prototypes, the bind(c) interfaces mlxc_<x> bound to mlx_<x>
                         (mlx-c's internal _mlx_<x> become mlxc_internal_<x>).
  mlxf_c_signatures.f90  the C signature classes of the library's helpers as abstract interfaces mlxc_<class>_op,
                         one per line of scripts/mlxc_signatures.txt (or --signatures LEDGER): each has the
                         characteristics of the mlx-c function its line names, read from the headers, so that a
                         header changing a class fails the build where a helper is handed a function of it.
  mlxc_coverage.txt      the generated and the skipped names, sorted.
  mlxf_c_features.inc    the attention ABI and availability of optional backend queries.
It skips static declarations, preprocessor-excluded blocks (float16 and bfloat16 entry points; MSVC and C++
branches), variadic functions and the functions taking mlx_io_vtable (a struct of function pointers passed by
value; IO is out of scope), and prints the skip list. It exits with 2 on a C type the mapping table does not
map or a struct it does not know. With --expect LIST (the names scripts/list_mlxc_prototypes.py writes) it exits
with 3 unless the generated and skipped names together equal LIST. --list-outputs prints the .f90 files it
would write, one per line, and writes nothing.
With --probe <header> (the ABI probe of the test build, src/test/framework/mlxf_abi_probe.h) it reads mlx-c's headers for
their types only and writes nothing of the layer above: it writes <output dir>/mlxf_c_abi_probe.f90, the module
mlxf_c_abi_probe with the bind(c) interfaces of the probe header's mlx_abiprobe_* prototypes, made by the same
mapping table, and two procedures that report, by C name, the size, alignment and field offsets of every bind(c)
struct of mlxf_c_types and the value of every enumerator as Fortran sees them, for the probe to compare with C's.
Python 3.7 or newer, standard library only.
"""
import glob
import os
import re
import sys
import subprocess

# ---- the one mapping table: C type (const kept where it matters) -> (Fortran type, kind of dummy) --------
# kinds: 'value' (by value), 'ref' (a pointer to one object the callee may set: intent(inout)),
# 'array_in' (a pointer to an array the callee reads: intent(in), assumed size), 'ret' (a function result)
SCALARS = {
    'int':             ('integer(c_int)', 'value'),
    'int*':            ('integer(c_int)', 'ref'),
    'const int*':      ('integer(c_int)', 'array_in'),
    'size_t':          ('integer(c_size_t)', 'value'),
    'size_t*':         ('integer(c_size_t)', 'ref'),
    'bool':            ('logical(c_bool)', 'value'),
    'bool*':           ('logical(c_bool)', 'ref'),
    'float':           ('real(c_float)', 'value'),
    'double':          ('real(c_double)', 'value'),
    'double*':         ('real(c_double)', 'ref'),
    'float*':          ('real(c_float)', 'ref'),
    'int8_t*':         ('integer(c_int8_t)', 'ref'),
    'int16_t*':        ('integer(c_int16_t)', 'ref'),
    'int32_t*':        ('integer(c_int32_t)', 'ref'),
    'int64_t*':        ('integer(c_int64_t)', 'ref'),
    'const int64_t*':  ('integer(c_int64_t)', 'array_in'),
    'const uint64_t*': ('integer(c_int64_t)', 'array_in'),
    'uint8_t*':        ('integer(c_int8_t)', 'ref'),
    'uint16_t*':       ('integer(c_int16_t)', 'ref'),
    'uint32_t*':       ('integer(c_int32_t)', 'ref'),
    'uint64_t*':       ('integer(c_int64_t)', 'ref'),
    'uintptr_t':       ('integer(c_intptr_t)', 'value'),
    'uint64_t':        ('integer(c_int64_t)', 'value'),
    'mlx_complex64_t*': ('complex(c_float_complex)', 'ref'),
    'const char*':     ('character(kind=c_char)', 'array_in'),
    'char**':          ('type(c_ptr)', 'ref'),
    'const char**':    ('type(c_ptr)', 'ref'),
    'void*':           ('type(c_ptr)', 'value'),
    'void**':          ('type(c_ptr)', 'ref'),
    'const void*':     ('type(c_ptr)', 'value'),
    'FILE*':           ('type(c_ptr)', 'value'),
}
RETURNS = {
    'int':    'integer(c_int)',
    'size_t': 'integer(c_size_t)',
    'bool':   'logical(c_bool)',
}
# a pointer result (const T*) is a type(c_ptr); handles and value structs return their bind(c) type; enums int
POINTER_RESULT = 'type(c_ptr)'
SKIP_TYPES = {'float16_t': 'a float16 entry point', 'bfloat16_t': 'a bfloat16 entry point',
              'mlx_io_vtable': 'takes mlx_io_vtable, a struct of function pointers (IO is out of scope)'}
# structs that are not handles and not value structs of mappable fields: known, skipped by SKIP_TYPES
KNOWN_UNMAPPED_STRUCTS = {'mlx_io_vtable'}
ISO_NAMES = ('c_int', 'c_size_t', 'c_bool', 'c_float', 'c_double', 'c_int8_t', 'c_int16_t', 'c_int32_t',
             'c_int64_t', 'c_intptr_t', 'c_float_complex', 'c_char', 'c_ptr', 'c_funptr', 'c_null_ptr')


class GenError(Exception):
    pass


def header_dir(path):
    for cand in (os.path.join(path, 'mlx', 'c'), path):
        if glob.glob(os.path.join(cand, '*.h')):
            return cand
    return None


def strip_comments(text):
    text = re.sub(r'/\*.*?\*/', lambda m: '\n' * m.group(0).count('\n'), text, flags=re.S)
    return re.sub(r'//[^\n]*', '', text)


def preprocess(text):
    """(active text, excluded text): #ifdef/#ifndef/#else/#endif evaluated against the #defines seen;
    any other #if is taken as false (the float16 and compiler-specific branches)"""
    defined, stack, active, excluded = set(), [], [], []
    for line in text.split('\n'):
        s = line.strip()
        on = all(stack)
        m = re.match(r'#\s*(ifdef|ifndef|if|else|elif|endif|define)\b\s*(\w*)', s)
        if m:
            d, name = m.group(1), m.group(2)
            if d == 'ifdef':
                stack.append(name in defined)
            elif d == 'ifndef':
                stack.append(name not in defined)
            elif d == 'if':
                stack.append(False)
            elif d in ('else', 'elif'):
                stack[-1] = not stack[-1] if d == 'else' else False
            elif d == 'endif':
                stack.pop()
            elif d == 'define' and on and name:
                defined.add(name)
            continue
        if s.startswith('#'):
            continue
        (active if on else excluded).append(line)
    return '\n'.join(active), '\n'.join(excluded)


def statements(text):
    """top-level statements ended by ';' (braces of struct and enum bodies kept inside)"""
    out, buf, depth = [], [], 0
    for c in text:
        if c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
        if c == ';' and depth == 0:
            out.append(' '.join(''.join(buf).split()))
            buf = []
        else:
            buf.append(c)
    return [s for s in out if s]


def split_params(text):
    parts, depth, cur = [], 0, ''
    for c in text:
        if c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
        if c == ',' and depth == 0:
            parts.append(cur.strip())
            cur = ''
        else:
            cur += c
    if cur.strip():
        parts.append(cur.strip())
    return parts


def norm_type(t):
    """'const  mlx_array *' -> 'const mlx_array*'; a const on a by-value type is dropped"""
    t = ' '.join(t.replace('*', ' * ').split()).replace(' *', '*')
    if '*' not in t and t.startswith('const '):
        t = t[6:]
    return t


class Model:
    def __init__(self):
        self.handles = {}     # C name -> header
        self.structs = {}     # C name -> (header, [(ctype, field)])
        self.enums = {}       # C name -> (header, [(enumerator, value)])
        self.funptrs = set()  # typedef'd function pointer types
        self.aliases = {}     # typedef T name (scalar aliases): name -> T
        self.protos = []      # (header, name, ret, [params]) of active declarations
        self.excluded = []    # (header, name) declared in excluded blocks

    def parse(self, header, text):
        active, excluded = preprocess(strip_comments(text))
        # the excluded text mixes branches (an unbalanced `extern "C" {` among them): cut at ';' only
        for st in excluded.split(';'):
            st = ' '.join(st.split()).rsplit('{', 1)[-1].rsplit('}', 1)[-1].strip()
            m = re.search(r'\b(_?mlx_\w+)\s*\(', st)
            if m and not st.startswith(('typedef', 'static')):
                self.excluded.append((header, m.group(1)))
        for st in statements(active):
            st = re.sub(r'^extern\s+"C"\s*\{?', '', st).strip().lstrip('}').strip()
            if not st or st.startswith('static'):
                continue
            if st.startswith('typedef'):
                self.parse_typedef(header, st)
                continue
            m = re.match(r'^(.*?)\b(_?mlx_\w+)\s*\((.*)\)$', st, re.S)
            if not m:
                continue
            ret, name, params = norm_type(m.group(1)), m.group(2), m.group(3).strip()
            self.protos.append((header, name, ret, [] if params in ('', 'void') else split_params(params)))

    def parse_typedef(self, header, st):
        m = re.match(r'^typedef\s+struct\s+\w+\s*\{(.*)\}\s*(\w+)$', st, re.S)
        if m:
            fields = [f.strip() for f in m.group(1).split(';') if f.strip()]
            name = m.group(2)
            if fields == ['void* ctx'] or fields == ['void *ctx']:
                self.handles[name] = header
            else:
                parsed = []
                for f in fields:
                    fm = re.match(r'^(.*?)(\w+)$', f)
                    parsed.append((norm_type(fm.group(1)), fm.group(2)) if fm else (f, ''))
                self.structs[name] = (header, parsed)
            return
        if re.match(r'^typedef\s+struct\s+\w+\s+\w+$', st):
            return  # a forward declaration; the body is in another header
        m = re.match(r'^typedef\s+enum\s+\w+\s*\{(.*)\}\s*(\w+)$', st, re.S)
        if m:
            vals, nxt = [], 0
            for e in [x.strip() for x in m.group(1).split(',') if x.strip()]:
                em = re.match(r'^(\w+)\s*(?:=\s*(.+))?$', e)
                if em.group(2) is not None:
                    nxt = int(em.group(2), 0)
                vals.append((em.group(1), nxt))
                nxt += 1
            self.enums[m.group(2)] = (header, vals)
            return
        m = re.match(r'^typedef\s+.*\(\s*\*\s*(\w+)\s*\)\s*\(.*\)$', st, re.S)
        if m:
            self.funptrs.add(m.group(1))
            return
        m = re.match(r'^typedef\s+(.+?)\s+(\w+)$', st)
        if m:
            self.aliases[m.group(2)] = m.group(1)


def f_name(cname):
    if cname.startswith('_mlx_'):
        return 'mlxc_internal_' + cname[5:]
    return 'mlxc_' + cname[4:]


def enum_name(cname):
    return 'MLXC_' + cname[4:] if cname.startswith('MLX_') else 'MLXC_' + cname


def map_param(model, p, idx):
    """(Fortran declaration, dummy name, types used) of one C parameter; raises GenError if unmapped"""
    fm = re.match(r'^.*\(\s*\*\s*(\w+)\s*\)\s*\(.*\)$', p, re.S)
    if fm:
        return 'type(c_funptr), value', set(), fm.group(1)
    m = re.match(r'^(.*?)(\w+)$', p)
    if m and m.group(1).strip() and not m.group(1).strip().endswith(('struct', 'const')):
        ctype, name = norm_type(m.group(1)), m.group(2)
    else:
        ctype, name = norm_type(p), 'arg%d' % idx
    return map_ctype(model, ctype) + (name,)


def map_ctype(model, ctype):
    base = ctype.replace('const ', '').rstrip('*')
    nptr = ctype.count('*')
    const = ctype.startswith('const ')
    if ctype in SCALARS:
        ftype, kind = SCALARS[ctype]
        return declare(ftype, kind), set()
    if base in model.handles or base in model.structs:
        used = {f_name(base)}
        if nptr == 0:
            return declare('type(%s)' % f_name(base), 'value'), used
        if nptr == 1 and const:
            return declare('type(%s)' % f_name(base), 'array_in'), used
        if nptr == 1:
            return declare('type(%s)' % f_name(base), 'ref'), used
    if base in model.enums:
        if nptr == 0:
            return declare('integer(c_int)', 'value'), set()
        if nptr == 1 and not const:
            return declare('integer(c_int)', 'ref'), set()
    if base in model.funptrs and nptr == 0:
        return declare('type(c_funptr)', 'value'), set()
    raise GenError('unmapped C type "%s"' % ctype)


def declare(ftype, kind):
    if kind == 'value':
        return ftype + ', value'
    if kind == 'ref':
        return ftype + ', intent(inout)'
    if kind == 'array_in':
        return ftype + ', intent(in)'
    raise GenError('unknown kind ' + kind)


def map_return(model, ret):
    if ret == 'void':
        return None, set()
    if ret in RETURNS:
        return RETURNS[ret], set()
    if ret.endswith('*'):
        return POINTER_RESULT, set()
    if ret in model.handles or ret in model.structs:
        return 'type(%s)' % f_name(ret), {f_name(ret)}
    if ret in model.enums:
        return 'integer(c_int)', set()
    raise GenError('unmapped C result type "%s"' % ret)


def skip_reason(model, ret, params):
    text = ' '.join([ret] + params)
    if '...' in params:
        return 'variadic'
    for t, why in SKIP_TYPES.items():
        if re.search(r'\b%s\b' % t, text):
            return why
    return None


def iso_import(text):
    used = [n for n in ISO_NAMES if re.search(r'\b%s\b' % n, text)]
    return 'use, intrinsic :: iso_c_binding, only: ' + ', '.join(used) if used else ''


def types_module(model):
    lines = ['!@descr: generated from the mlx-c headers: the handle types, value structs and enumerators of mlx-c',
             '! Do not edit: scripts/gen_mlxc_bindings.py writes this file at build time.',
             'module mlxf_c_types', '@ISO@', 'implicit none', '']
    body = []
    for name in sorted(model.handles):
        body += ['! %s (%s)' % (name, model.handles[name]), 'type, bind(c) :: %s' % f_name(name),
                 '    type(c_ptr) :: ctx = c_null_ptr', 'end type %s' % f_name(name), '']
    for name in sorted(model.structs):
        header, fields = model.structs[name]
        if name in KNOWN_UNMAPPED_STRUCTS:
            continue
        body += ['! %s (%s)' % (name, header), 'type, bind(c) :: %s' % f_name(name)]
        for ctype, field in fields:
            try:
                decl, _ = map_ctype(model, ctype)
            except GenError:
                raise GenError('unknown struct %s: field "%s %s"' % (name, ctype, field))
            ftype = decl.split(',')[0]
            body.append('    %s :: %s' % (ftype, field))
        body += ['end type %s' % f_name(name), '']
    for name in sorted(model.enums):
        header, vals = model.enums[name]
        body.append('! %s (%s)' % (name, header))
        for e, v in vals:
            body.append('integer(c_int), parameter :: %s = %d_c_int' % (enum_name(e), v))
        body.append('')
    text = '\n'.join(lines + body).rstrip() + '\n\nend module mlxf_c_types\n'
    return text.replace('@ISO@', iso_import('\n'.join(body)))


def interface_body(model, name, ret, params, fn=None):
    """(the interface body of prototype name, the mlxf_c_types names it uses); with fn, the abstract interface
    of that name (bind(c) without a binding label) with the same characteristics"""
    fret, used_types = map_return(model, ret)
    used_types = set(used_types)
    decls = []
    for i, p in enumerate(params, 1):
        decl, u, dname = map_param(model, p, i)
        used_types |= u
        if decl.endswith('intent(in)'):
            dname_decl = dname + '(*)'
        else:
            dname_decl = dname
        decls.append((decl, dname_decl, dname))
    bind = 'bind(c)' if fn else 'bind(c, name=\'%s\')' % name
    fn = fn or f_name(name)
    args = ', '.join(d[2] for d in decls)
    kind = 'function' if fret else 'subroutine'
    head = '    %s %s(%s) %s' % (kind, fn, ' ' + args + ' ' if args else '', bind)
    body = [head, '        import']
    width = max([len(d[0]) for d in decls] + [len(fret or '')])
    for decl, dd, _ in decls:
        body.append('        %s :: %s' % (decl.ljust(width), dd))
    if fret:
        body.append('        %s :: %s' % (fret.ljust(width), fn))
    body.append('    end %s %s' % (kind, fn))
    return '\n'.join(body), used_types


def header_module(model, header, protos, mod=None):
    mod = mod or 'mlxf_c_' + header[:-2]
    used_types, ifaces = set(), []
    for name, ret, params in protos:
        body, used = interface_body(model, name, ret, params)
        used_types |= used
        ifaces.append(body)
    text_ifaces = '\n\n'.join(ifaces)
    lines = ['!@descr: generated from mlx-c\'s %s: bind(c) interfaces mlxc_<x> bound to mlx_<x>' % header,
             '! Do not edit: scripts/gen_mlxc_bindings.py writes this file at build time.',
             'module ' + mod]
    iso = iso_import(text_ifaces)
    if iso:
        lines.append(iso)
    if used_types:
        lines.append('use mlxf_c_types, only: ' + ', '.join(sorted(used_types)))
    lines += ['implicit none', '', 'interface', '', text_ifaces, '', 'end interface', '', 'end module ' + mod, '']
    return mod, '\n'.join(lines)


SIGNATURES_MODULE = 'mlxf_c_signatures'
SIGNATURES_LEDGER = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'mlxc_signatures.txt')


def read_signatures(path):
    """[(class, mlx-c function)] of the ledger, in its order"""
    out, seen = [], set()
    with open(path) as f:
        for k, line in enumerate(f, 1):
            line = line.split('#', 1)[0].strip()
            if not line:
                continue
            parts = line.split()
            if len(parts) != 2 or not re.match(r'^mlxc_\w+_op$', parts[0]) or not parts[1].startswith('mlx_'):
                raise GenError('%s:%d: not "<mlxc_<class>_op> <mlx-c function>": %s' % (path, k, line))
            if parts[0].lower() in seen:
                raise GenError('%s:%d: class %s listed twice' % (path, k, parts[0]))
            seen.add(parts[0].lower())
            out.append((parts[0], parts[1]))
    return out


def c_signature(ret, params, width=116):
    """the comment lines '! <ret> f(<params>)' of a class, wrapped at commas"""
    words = ['%s f(' % ret] + [p + (', ' if i < len(params) - 1 else ')') for i, p in enumerate(params)]
    if not params:
        words = ['%s f(void)' % ret]
    lines, cur = [], '    ! '
    for w in words:
        if len(cur) + len(w.rstrip()) > width and cur.strip() != '!':
            lines.append(cur.rstrip())
            cur = '    ! '
        cur += w
    lines.append(cur.rstrip())
    return lines


def signatures_module(model, generated, ledger):
    """the C signature classes of the library: per ledger line the abstract interface <class> with the
    characteristics of the named mlx-c function's prototype, as the headers declare it"""
    protos = {p[0]: p for p in generated}
    used_types, ifaces = set(), []
    for cls, cname in read_signatures(ledger):
        if cname not in protos:
            raise GenError('%s: %s names %s, which the headers do not declare or the layer skips'
                           % (os.path.basename(ledger), cls, cname))
        _, ret, params = protos[cname]
        body, used = interface_body(model, cname, ret, params, fn=cls)
        used_types |= used
        ifaces.append('\n'.join(c_signature(ret, [' '.join(p.split()) for p in params]) + [body]))
    text_ifaces = '\n\n'.join(ifaces)
    lines = ['!@descr: generated from the mlx-c headers and scripts/mlxc_signatures.txt: the C signature classes as abstract interfaces',
             '! Do not edit: scripts/gen_mlxc_bindings.py writes this file at build time. A class is the signature of',
             '! the mlx-c function its ledger line names; a helper takes any function of the class as procedure(<class>).',
             'module ' + SIGNATURES_MODULE]
    iso = iso_import(text_ifaces)
    if iso:
        lines.append(iso)
    if used_types:
        lines.append('use mlxf_c_types, only: ' + ', '.join(sorted(used_types)))
    lines += ['implicit none', '', 'abstract interface', '', text_ifaces, '', 'end interface', '',
              'end module ' + SIGNATURES_MODULE, '']
    return '\n'.join(lines)


PROBE_MODULE = 'mlxf_c_abi_probe'
PROBE_ISO = ('c_char', 'c_int', 'c_intptr_t', 'c_loc', 'c_ptr', 'c_size_t', 'c_sizeof')


def probe_module(model, protos):
    """the probe's interfaces, and the layouts of the structs and the values of the enumerators as Fortran sees
    them: a struct's alignment is the offset of a member that follows one character"""
    _, text = header_module(model, 'probe', protos, PROBE_MODULE)
    head, tail = text.split('\nimplicit none\n', 1)
    structs = sorted(model.handles) + sorted(n for n in model.structs if n not in KNOWN_UNMAPPED_STRUCTS)
    enums = [(e, enum_name(e)) for name in sorted(model.enums) for e, _ in model.enums[name][1]]
    fields = {n: ['ctx'] for n in model.handles}
    fields.update({n: [f for _, f in model.structs[n][1]] for n in structs if n in model.structs})
    pads = []
    for n in structs:
        pads += ['! %s after one character: its alignment is the offset of x' % n,
                 'type, bind(c) :: pad_%s' % f_name(n), '    character(kind=c_char) :: c',
                 '    type(%s) :: x' % f_name(n), 'end type pad_%s' % f_name(n), '']
    lay = ['    ! the C name, size and alignment of bind(c) struct k (1 to %d), and the offsets (fields(1:2)) and sizes'
           % len(structs), '    ! (fields(3:4)) of its first two fields',
           '    subroutine mlxf_abi_struct_layout( k, name, size, align, fields )',
           '        integer,           intent(in)  :: k', '        character(len=64), intent(out) :: name',
           '        integer(c_size_t), intent(out) :: size, align, fields(4)']
    for i, n in enumerate(structs, 1):
        lay.append('        type(%s), target :: s%d' % (f_name(n), i))
        lay.append('        type(pad_%s), target :: p%d' % (f_name(n), i))
    lay += ['        name    = \'\'', '        size    = 0', '        align   = 0', '        fields  = 0',
            '        select case( k )']
    for i, n in enumerate(structs, 1):
        lay += ['            case( %d )' % i, '                name  = \'%s\'' % n,
                '                size  = c_sizeof(s%d)' % i,
                '                align = mlxf_abi_offset(c_loc(p%d%%x), c_loc(p%d))' % (i, i)]
        for j, f in enumerate(fields[n][:2], 1):
            lay.append('                fields(%d) = mlxf_abi_offset(c_loc(s%d%%%s), c_loc(s%d))' % (j, i, f, i))
            lay.append('                fields(%d) = c_sizeof(s%d%%%s)' % (j + 2, i, f))
    lay += ['        end select', '    end subroutine mlxf_abi_struct_layout', '',
            '    ! the C name and the value of enumerator k (1 to %d)' % len(enums),
            '    subroutine mlxf_abi_enumerator( k, name, value )',
            '        integer,           intent(in)  :: k', '        character(len=64), intent(out) :: name',
            '        integer(c_int),    intent(out) :: value', '        name  = \'\'', '        value = -1',
            '        select case( k )']
    for i, (c, f) in enumerate(enums, 1):
        lay += ['            case( %d )' % i, '                name  = \'%s\'' % c, '                value = %s' % f]
    lay += ['        end select', '    end subroutine mlxf_abi_enumerator', '',
            '    ! the distance in bytes from address b to address a',
            '    integer(c_size_t) function mlxf_abi_offset( a, b )',
            '        type(c_ptr), intent(in) :: a, b',
            '        mlxf_abi_offset = int(transfer(a, 0_c_intptr_t) - transfer(b, 0_c_intptr_t), c_size_t)',
            '    end function mlxf_abi_offset']
    used = sorted(set([f_name(n) for n in structs] + [f for _, f in enums]))
    lines = head.split('\n')
    lines = [l for l in lines if not l.startswith('use, intrinsic :: iso_c_binding') and
             not l.startswith('use mlxf_c_types')]
    body = text.split('\nimplicit none\n', 1)[1].rsplit('\nend module ' + PROBE_MODULE, 1)[0]
    iso = sorted(set(PROBE_ISO) | set(n for n in ISO_NAMES if re.search(r'\b%s\b' % n, body)))
    out = lines[:3] + ['use, intrinsic :: iso_c_binding, only: ' + ', '.join(iso),
                       'use mlxf_c_types, only: ' + ', '.join(used), 'implicit none', '',
                       'integer, parameter :: MLXF_ABI_NSTRUCTS = %d' % len(structs),
                       'integer, parameter :: MLXF_ABI_NENUMS = %d' % len(enums), ''] + pads
    out += [body.strip('\n'), '', 'contains', ''] + lay + ['', 'end module ' + PROBE_MODULE, '']
    out[0] = '!@descr: generated from the ABI probe header: the probe\'s bind(c) interfaces, and the layouts as Fortran sees them'
    return '\n'.join(out)


def check_names(model):
    """Fortran names are case-insensitive: no two generated entities may collide"""
    seen = {}
    names = [f_name(n) for n in model.handles] + [f_name(n) for n in model.structs]
    names += [enum_name(e) for _, vals in model.enums.values() for e, _ in vals]
    names += [f_name(p[1]) for p in model.protos]
    for n in names:
        k = n.lower()
        if k in seen and seen[k] != n:
            raise GenError('generated names collide: %s and %s' % (seen[k], n))
        if len(n) > 63:
            raise GenError('generated name longer than 63 characters: %s' % n)
        seen[k] = n


def write_probe(model, outdir):
    path = sys.argv[sys.argv.index('--probe') + 1]
    probe = Model()
    with open(path, encoding='utf-8', errors='replace') as f:
        probe.parse(os.path.basename(path), f.read())
    protos = [(n, r, p) for _, n, r, p in probe.protos if n.startswith('mlx_abiprobe_')]
    try:
        text = probe_module(model, protos)
    except GenError as e:
        print('gen_mlxc_bindings: error: %s' % e, file=sys.stderr)
        return 2
    os.makedirs(outdir, exist_ok=True)
    with open(os.path.join(outdir, PROBE_MODULE + '.f90'), 'w') as f:
        f.write(text)
    print('gen_mlxc_bindings: --probe: %d interfaces in %s' % (len(protos), PROBE_MODULE))
    return 0


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    expect = None
    if '--expect' in sys.argv:
        expect = sys.argv[sys.argv.index('--expect') + 1]
        args = [a for a in args if a != expect]
    if '--probe' in sys.argv:
        args = [a for a in args if a != sys.argv[sys.argv.index('--probe') + 1]]
    ledger = SIGNATURES_LEDGER
    if '--signatures' in sys.argv:
        ledger = sys.argv[sys.argv.index('--signatures') + 1]
        args = [a for a in args if a != ledger]
    if len(args) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    hdir, outdir = header_dir(args[0]), args[1]
    if hdir is None:
        print('gen_mlxc_bindings: no headers under %s' % args[0], file=sys.stderr)
        return 2
    model = Model()
    headers = sorted(os.path.basename(h) for h in glob.glob(os.path.join(hdir, '*.h')))
    for h in headers:
        with open(os.path.join(hdir, h), encoding='utf-8', errors='replace') as f:
            model.parse(h, f.read())
    if '--probe' in sys.argv:
        return write_probe(model, outdir)
    by_header, skipped = {}, []
    for h, name, ret, params in model.protos:
        why = skip_reason(model, ret, params)
        if why:
            skipped.append((name, why))
        else:
            by_header.setdefault(h, []).append((name, ret, params))
    for h, name in model.excluded:
        why = 'preprocessor-excluded'
        for t, w in SKIP_TYPES.items():
            if t.replace('_t', '') in name:
                why = 'preprocessor-excluded (%s)' % w
        skipped.append((name, why))
    outputs = ['mlxf_c_types.f90'] + ['mlxf_c_%s.f90' % h[:-2] for h in sorted(by_header)]
    outputs.append(SIGNATURES_MODULE + '.f90')
    if '--list-outputs' in sys.argv:
        for o in outputs:
            print(os.path.join(outdir, o))
        return 0
    try:
        check_names(model)
        files = {'mlxf_c_types.f90': types_module(model)}
        for h in sorted(by_header):
            mod, text = header_module(model, h, by_header[h])
            files[mod + '.f90'] = text
        files[SIGNATURES_MODULE + '.f90'] = signatures_module(
            model, [p for ps in by_header.values() for p in ps], ledger)
    except GenError as e:
        print('gen_mlxc_bindings: error: %s' % e, file=sys.stderr)
        return 2
    os.makedirs(outdir, exist_ok=True)
    # The same check runs in the installed package, where only CMake and Fortran are available.
    inspector = os.path.join(os.path.dirname(__file__), '..', 'cmake', 'MLXCIdentity.cmake')
    header = os.path.join(hdir, 'fast.h')
    check = subprocess.run(['cmake', '-DHEADER=' + header, '-P', inspector], stdout=subprocess.PIPE, text=True)
    arity = check.stdout.strip()
    if check.returncode or arity not in ('10', '11'):
        print('gen_mlxc_bindings: ' + arity, file=sys.stderr)
        return 2
    names = {name for _, name, _, _ in model.protos}
    with open(os.path.join(outdir, 'mlxf_c_features.inc'), 'w') as f:
        f.write('#define MLXF_ATTENTION_HAS_WINDOW_SIZE %d\n' % (arity == '11'))
        f.write('#define MLXF_HAS_CUDA_ARCH_LIST %d\n' % ('mlx_cuda_get_arch_list' in names))
        f.write('#define MLXF_HAS_METAL_NAX %d\n' % ('mlx_metal_is_nax_available' in names))
    for name, text in files.items():
        with open(os.path.join(outdir, name), 'w') as f:
            f.write(text)
    generated = sorted(p[0] for ps in by_header.values() for p in ps)
    covered = sorted(set(generated) | set(n for n, _ in skipped))
    with open(os.path.join(outdir, 'mlxc_coverage.txt'), 'w') as f:
        f.write(''.join(n + '\n' for n in covered))
    print('gen_mlxc_bindings: %d signature classes in %s' % (len(read_signatures(ledger)), SIGNATURES_MODULE))
    print('gen_mlxc_bindings: %d interfaces in %d modules, %d handle types, %d value structs, %d enumerations; '
          'skipped %d:' % (len(generated), len(files) - 2, len(model.handles),
                           len(model.structs) - len(KNOWN_UNMAPPED_STRUCTS), len(model.enums), len(skipped)))
    for n, why in sorted(skipped):
        print('    skipped %-40s %s' % (n, why))
    if expect:
        with open(expect) as f:
            want = sorted(set(l.strip() for l in f if l.strip()))
        missing = sorted(set(want) - set(covered))
        extra = sorted(set(covered) - set(want))
        if missing or extra:
            for n in missing:
                print('gen_mlxc_bindings: coverage: %s is in the prototype list, neither generated nor skipped' % n,
                      file=sys.stderr)
            for n in extra:
                print('gen_mlxc_bindings: coverage: %s is generated or skipped but not in the prototype list' % n,
                      file=sys.stderr)
            return 3
        print('gen_mlxc_bindings: coverage: %d generated + %d skipped = %d names, the prototype list'
              % (len(generated), len(skipped), len(want)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
