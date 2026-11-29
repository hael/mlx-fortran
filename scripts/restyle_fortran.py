#!/usr/bin/env python3
"""Bring named Fortran files into the house layout (skill mlxf-modern-fortran: aligned `::`
and intent columns, named procedure ends) without changing a token. Lifted from XEMA.

    scripts/restyle_fortran.py FILE ...           rewrite in place
    scripts/restyle_fortran.py --check FILE ...   change nothing; exit 1 if a file would change
    scripts/restyle_fortran.py --check --tree     the same over every .f90/.F90 under src/ and test/ (the static gate)
    scripts/restyle_fortran.py --ends-only FILE ... name the ends and touch nothing else
    scripts/restyle_fortran.py --case-indent FILE ... indent the arms of select blocks and touch nothing else

What it does, and nothing else:
  - `end subroutine` / `end function` / `end type` get their name;
  - a comma is followed by a space; `=` at statement level, `=>` and the
    relational operators get a space on each side where one is missing
    (existing wider spacing - a hand-aligned column - is kept; `=` inside
    parentheses, the keyword-argument form, is left as written);
  - `;` is followed by one space; `.not.` is followed by one space; a whitespace-only line is emptied;
  - a procedure statement's dummy list has a blank inside each parenthesis: `name( a, b )`;
  - procedures under `contains` are separated by one blank line, added where none is, and so are the bodies
    inside an `interface ... end interface` block (none before its `end interface`);
    a module-level `contains` has a blank line on each side, and so does a `contains` inside a procedure (not
    one of a derived type, whose type-bound procedures stay as written), and a module-level `end type` or `end interface`
    one after it (except a type followed by a constant of that type);
  - a run of declarations at one indent has its attribute column and its `::`
    aligned; dummies and locals align apart; a line much wider than the rest
    stays out of the alignment so it cannot drag the column right. A run whose
    `::` already share a column is left as written, and a trailing comment
    keeps its column.
  - a parameter's `=` aligns within its run: a run of parameters only is a table, so its names and `=` align too;
    a full-line comment between parameters keeps the table going, a blank line ends it; a derived type's header
    is not a declaration. A module-level parameter continued over lines has a blank line above it (above its
    comments) and below it where a parameter is its neighbour; never two blank lines in a row.
It never joins, splits or moves a line (the one addition is the blank line between procedures), and never
looks inside a string, a
comment, a `!$` line or a preprocessor line. The one re-indentation is
--case-indent: `case` / `type is` / `class is` arms sit four columns inside
their `select` (skill mlxf-modern-fortran), so a block whose arms are flush with it has its
whole interior moved right by four.

The proof, per file, before writing: line for line over the non-blank lines, the code with all
whitespace outside strings removed (and procedure-end names dropped) equals
the original, and every comment is unchanged. Files are named explicitly, or
--tree names every Fortran file under src/ and test/.
"""
import os
import re
import statistics
import sys

PROC = re.compile(
    r'^\s*(?!end\b)((pure|impure|elemental|recursive|module)\s+)*'
    r'((integer|real|logical|complex|character|type|class|double\s+precision)\s*(\([^()]*(\([^()]*\))?[^()]*\))?\s+)?'
    r'((pure|impure|elemental|recursive)\s+)*(subroutine|function)\s+(\w+)', re.I)
END_PROC = re.compile(r'^(\s*end\s*(subroutine|function))\b\s*(\w*)\s*$', re.I)
TYPE_DEF = re.compile(r'^\s*type\s*(,[^:]*)?::\s*(\w+)\s*$|^\s*type\s+(\w+)\s*$', re.I)
END_TYPE = re.compile(r'^(\s*end\s*type)\b\s*(\w*)\s*$', re.I)
IO_UNIT = re.compile(r'\b(write|read)\s*\([^,()]*,$', re.I)
RELATIONAL = ('==', '/=', '<=', '>=', '=>', '<', '>')


def split_code(line, in_string=None):
    """(segments, comment): segments alternate code and string text, [(is_string, text), ...]"""
    segs, cur, quote, i = [], '', in_string, 0
    while i < len(line):
        c = line[i]
        if quote:
            cur += c
            if c == quote:
                segs.append((True, cur))
                cur, quote = '', None
        elif c in '\'"':
            if cur:
                segs.append((False, cur))
            cur, quote = c, c
        elif c == '!':
            if cur:
                segs.append((False, cur))
            return segs, line[i:], None
        else:
            cur += c
        i += 1
    if cur:
        segs.append((bool(quote), cur))
    return segs, '', quote


def space_operators(code, depth, more=False):
    """one code segment with the missing operator spaces added; returns (text, depth). more: a string
    segment follows, so a comma or an operator ending this segment is still followed by text"""
    out, i, n = '', 0, len(code)

    def followed(k):
        return (k < n and code[k] not in ' \t') or (k == n and more)

    while i < n:
        c = code[i]
        if c in '([':
            depth += 1
        elif c in ')]':
            depth = max(0, depth - 1)
        if c == ',':
            out += ','
            # (:,:) stays tight, the house form of an assumed-shape rank
            tight = out.rstrip().endswith(':,') and code[i + 1:i + 2] == ':'
            # write(unit,'(A)'): an I/O control list keeps its unit tight with its format
            tight = tight or bool(IO_UNIT.search(out))
            if followed(i + 1) and not tight:
                out += ' '
            i += 1
            continue
        if c == ';':
            out += ';'
            if followed(i + 1):
                out += ' '
            i += 1
            continue
        if code[i:i + 5].lower() == '.not.':
            out += code[i:i + 5]
            i += 5
            if followed(i):
                out += ' '
            continue
        op = next((o for o in RELATIONAL if code.startswith(o, i)), None)
        if op is None and c == '=' and depth == 0:
            op = '='
        # operator(==) and assignment(=) name an operator; they are not one
        if op and out.rstrip().endswith('(') and code[i + len(op):].lstrip().startswith(')'):
            op = None
        if op is None:
            out += c
            i += 1
            continue
        if out and out[-1] not in ' \t':
            out += ' '
        out += op
        i += len(op)
        if followed(i):
            out += ' '
    return out, depth


def restyle_spacing(lines):
    out, depth, continued, quote = [], 0, False, None
    for line in lines:
        s = line.lstrip()
        if s.startswith(('#', '!')) or not s:
            out.append(line)
            continue
        if not continued:
            depth = 0
        segs, comment, quote = split_code(line, quote)
        if quote:
            raise SystemExit('a string continues across lines; not restyled')
        text = ''
        for k, (is_string, seg) in enumerate(segs):
            if is_string:
                text += seg
            else:
                more = k + 1 < len(segs) and segs[k + 1][0]
                seg, depth = space_operators(seg, depth, more)
                text += seg
        continued = text.rstrip().endswith('&')
        out.append((text + comment).rstrip())
    return out


def name_ends(lines):
    out, stack, types = [], [], []
    for line in lines:
        code = split_code(line)[0]
        flat = ''.join(t for is_s, t in code if not is_s)
        t = TYPE_DEF.match(flat.rstrip())
        if t:
            types.append(t.group(2) or t.group(3))
        et = END_TYPE.match(flat.rstrip()) if not any(is_s for is_s, _ in code) else None
        if et:
            if not types:
                raise SystemExit('an end type without its type: ' + line.strip())
            tname = types.pop()
            if et.group(2) and et.group(2).lower() != tname.lower():
                raise SystemExit('end type name does not match: ' + line.strip())
            if not et.group(2):
                comment = split_code(line)[1]
                line = et.group(1) + ' ' + tname + (('  ' + comment) if comment else '')
            out.append(line)
            continue
        m = PROC.match(flat)
        if m and not flat.lstrip().lower().startswith('end'):
            stack.append(m.group(m.lastindex))
        e = END_PROC.match(flat.rstrip()) if not any(is_s for is_s, _ in code) else None
        if e:
            if not stack:
                raise SystemExit('an end without its procedure: ' + line.strip())
            name = stack.pop()
            if e.group(3) and e.group(3).lower() != name.lower():
                raise SystemExit('end name does not match its procedure: ' + line.strip())
            if not e.group(3):
                comment = split_code(line)[1]
                line = e.group(1) + ' ' + name + (('  ' + comment) if comment else '')
        out.append(line)
    return out


SELECT = re.compile(r'^\s*(\w+\s*:\s*)?select\s+(case|type)\b', re.I)
END_SELECT = re.compile(r'^\s*end\s*select\b', re.I)
ARM = re.compile(r'^\s*(case\b|type\s+is\b|class\s+(is|default)\b)', re.I)


def indent_case_arms(lines):
    """select blocks whose arms are flush with the select get their interior moved right by four"""
    lines = list(lines)
    changed = True
    while changed:
        changed = False
        stack = []
        for k, line in enumerate(lines):
            flat = ''.join(t for is_s, t in split_code(line)[0] if not is_s)
            if SELECT.match(flat):
                stack.append([k, len(line) - len(line.lstrip()), False])
            elif END_SELECT.match(flat) and stack:
                start, col, flush = stack.pop()
                if flush:
                    for j in range(start + 1, k):
                        if lines[j].strip() and not lines[j].lstrip().startswith('#'):
                            lines[j] = '    ' + lines[j]
                    changed = True
                    break
            elif stack and ARM.match(flat) and len(line) - len(line.lstrip()) == stack[-1][1]:
                stack[-1][2] = True
    return lines


def top_level_split(text, sep):
    parts, cur, depth = [], '', 0
    for c in text:
        if c in '([':
            depth += 1
        elif c in ')]':
            depth -= 1
        if c == sep and depth == 0:
            parts.append(cur)
            cur = ''
        else:
            cur += c
    parts.append(cur)
    return parts


def declaration(line):
    """(indent, spec, attrs, rest) for a one-line declaration, else None"""
    s = line.lstrip()
    if not s or s.startswith(('!', '#')) or s.lower().startswith(('use ', 'use,')):
        return None
    segs, comment, quote = split_code(line)
    flat = ''.join(('\0' * len(t)) if is_s else t for is_s, t in segs)
    if flat.rstrip().endswith('&') or flat.lstrip().startswith('&'):
        return None
    depth, at = 0, -1
    for i, c in enumerate(flat):
        if c in '([':
            depth += 1
        elif c in ')]':
            depth -= 1
        elif c == ':' and depth == 0 and flat[i:i + 2] == '::':
            at = i
            break
    if at < 0:
        return None
    code = ''.join(t for _, t in segs)
    lhs, rest = code[:at], code[at + 2:]
    if '\0' in flat[:at] or '=' in lhs.replace('(', ' ').split(' ')[0]:
        return None
    parts = [p.strip() for p in top_level_split(lhs.strip(), ',')]
    if not re.match(r'^(integer|real|logical|complex|character|type|class|procedure|double\s+precision|generic|final)\b',
                    parts[0], re.I):
        return None
    if re.match(r'^type$', parts[0], re.I):
        return None   # a derived type's header (type :: name) is not a declaration
    indent = line[:len(line) - len(s)]
    # the comment keeps its column when the code still fits left of it
    return indent, parts[0], parts[1:], rest.strip(), comment, (len(line) - len(comment)) if comment else 0


def is_dummy(d):
    """a dummy argument's declaration: an intent or value attribute, or a dummy procedure (procedure(iface)
    without pointer); mlx-fortran's addition to XEMA's intent-only test, so that all dummies align together"""
    attrs = [a.lower() for a in d[2]]
    if any(a.startswith('intent') or a == 'value' for a in attrs):
        return True
    return d[1].lower().replace(' ', '').startswith('procedure(') and 'pointer' not in attrs


def is_parameter(d):
    """a parameter declaration: its initializers align within their run (see align_declarations)"""
    return d is not None and any(a.lower() == 'parameter' for a in d[2])


def statement_head(lines, k):
    """(last line, declaration) of the declaration statement that starts at line k, else None. Only a parameter
    may run over several lines (its value ends with &); its continuation lines stay as written"""
    j = k
    while j + 1 < len(lines) and ''.join(t for _, t in split_code(lines[j])[0]).rstrip().endswith('&'):
        j += 1
    if j == k:
        d = declaration(lines[k])
        return (k, d) if d else None
    segs, comment, _ = split_code(lines[k])
    if comment:
        return None
    code = ''.join(t for _, t in segs).rstrip()
    stripped = code[:-1].rstrip()
    d = declaration(stripped)
    if not is_parameter(d):
        return None
    return j, (d[0], d[1], d[2], d[3] + code[len(stripped):], d[4], d[5])


def split_initializer(rest):
    """(name, value) of a parameter's NAME = VALUE, split at the first = outside parentheses; None for a statement
    that declares more than one entity (a comma outside parentheses and strings) or has no ="""
    depth, quote, cut = 0, None, -1
    for i, c in enumerate(rest):
        if quote:
            if c == quote:
                quote = None
        elif c in '\'"':
            quote = c
        elif c in '([':
            depth += 1
        elif c in ')]':
            depth -= 1
        elif c == ',' and depth == 0 and cut >= 0:
            return None
        elif c == '=' and depth == 0 and cut < 0:
            cut = i
    if cut < 0:
        return None
    return rest[:cut].strip(), rest[cut + 1:].strip()


def is_full_comment(line):
    s = line.lstrip()
    return s.startswith('!') and not s.startswith('!$')


def align_declarations(lines):
    """a run of declarations at one indent has its attribute column and its :: aligned; a parameter's name and
    = align within the run too. Full-line comments between declarations stay inside a run that holds a parameter
    (a parameter block is one table), and end any other run."""
    out, i = [], 0
    while i < len(lines):
        head = statement_head(lines, i)
        if head is None:
            out.append(lines[i])
            i += 1
            continue
        indent, dummy = head[1][0], is_dummy(head[1])

        def same(k):
            h = statement_head(lines, k)
            return h is not None and h[1][0] == indent and is_dummy(h[1]) == dummy

        entries, k, last = [], i, i
        while k < len(lines):
            h = statement_head(lines, k)
            if h is not None and same(k):
                entries.append(('decl', k, h[0], h[1]))
                last = h[0]
                k = h[0] + 1
                continue
            if is_full_comment(lines[k]):
                m = k
                while m < len(lines) and is_full_comment(lines[m]):
                    m += 1
                if m < len(lines) and same(m):
                    entries.extend(('comment', q) for q in range(k, m))
                    k = m
                    continue
            break
        if not any(e[0] == 'decl' and is_parameter(e[3]) for e in entries):
            cut = next((e for e in entries if e[0] == 'comment'), None)
            if cut is not None:
                entries = entries[:[e[0] for e in entries].index('comment')]
                last = max(e[2] for e in entries)
        run = [e for e in entries if e[0] == 'decl']
        end_line = last + 1
        # a run whose :: already share a column is somebody's alignment: its :: stay where they are
        keep = len(run) > 1 and len({lines[e[1]].index('::') for e in run}) == 1
        # a run of parameters only is a table: their names and = align; in a mixed run the names stay as written
        table = all(is_parameter(e[3]) and split_initializer(e[3][3]) is not None for e in run)
        if keep and not any(is_parameter(e[3]) for e in run):
            out.extend(lines[i:end_line])
            i = end_line
            continue
        specw = max([len(e[3][1]) + 1 for e in run if e[3][2]] or [0])
        intents = [a for e in run for a in e[3][2][-1:] if a.lower().startswith('intent')]
        iw = max([len(a) for a in intents] or [0])
        lefts = []
        for e in run:
            d = e[3]
            if d[2]:
                attrs = list(d[2])
                if attrs[-1].lower().startswith('intent') and len(attrs) == 1:
                    attrs[-1] = attrs[-1].ljust(iw)
                lefts.append((d[1] + ',').ljust(specw) + ' ' + ', '.join(attrs))
            else:
                lefts.append(d[1])
        widths = [len(x.rstrip()) for x in lefts]
        limit = statistics.median(widths) + 16
        col = max([w for w in widths if w <= limit] or [0])
        inits = [split_initializer(e[3][3]) for e in run if is_parameter(e[3])]
        names = [len(init[0]) for init in inits if init is not None]
        nlimit = statistics.median(names) + 16 if names else 0
        namew = max([w for w in names if w <= nlimit] or [0])
        widest = {}
        for e, left in zip(run, lefts):
            widest[id(e)] = left.rstrip()
        for entry in entries:
            if entry[0] == 'comment':
                out.append(lines[entry[1]])
                continue
            _, k, last_k, d = entry
            left = widest[id(entry)]
            pad = left.ljust(col) if len(left) <= limit else left
            init = split_initializer(d[3]) if is_parameter(d) else None
            if init is not None:
                name, value = init
                rest = (name.ljust(namew) if table and len(name) <= nlimit else name) + ' = ' + value
            else:
                rest = d[3]
            if keep:
                # the :: stay at their column; only a parameter's name and = are set
                if init is None:
                    out.append(lines[k])
                    out.extend(lines[k + 1:last_k + 1])
                    continue
                code = lines[k][:lines[k].index('::') + 2] + ' ' + rest
            else:
                code = (d[0] + pad + ' :: ' + rest).rstrip()
            if d[4]:
                code = code.ljust(d[5]) if len(code) + 2 <= d[5] else code + '  '
                code += d[4]
            out.append(code)
            out.extend(lines[k + 1:last_k + 1])
        i = end_line
    return out


def parameter_ending_at(lines, k, indent):
    """whether line k ends a parameter statement at this indent"""
    s = k
    while s > 0 and ''.join(t for _, t in split_code(lines[s - 1])[0]).rstrip().endswith('&'):
        s -= 1
    h = statement_head(lines, s)
    return h is not None and h[0] == k and is_parameter(h[1]) and h[1][0] == indent


def parameter_starting_at(lines, k, indent):
    """whether line k, or the first line after the comments that begin at k, starts a parameter statement at this
    indent"""
    while k < len(lines) and is_full_comment(lines[k]):
        k += 1
    h = statement_head(lines, k) if k < len(lines) else None
    return h is not None and is_parameter(h[1]) and h[1][0] == indent


def separate_continued_parameters(lines):
    """a module-level parameter continued over lines is set off from a neighbouring parameter by a blank line:
    above it (above the comments that introduce it) and below it; a procedure's declarations stay dense"""
    above = set()
    for k in range(len(lines)):
        h = statement_head(lines, k)
        if h is None or h[0] == k or not is_parameter(h[1]) or h[1][0]:
            continue
        indent = h[1][0]
        c = k
        while c > 0 and is_full_comment(lines[c - 1]):
            c -= 1
        if c > 0 and lines[c - 1].strip() and parameter_ending_at(lines, c - 1, indent):
            above.add(c)
        e = h[0] + 1
        if e < len(lines) and lines[e].strip() and parameter_starting_at(lines, e, indent):
            above.add(e)
    out = []
    for k, line in enumerate(lines):
        if k in above:
            out.append('')
        out.append(line)
    return out


def space_dummy_lists(lines):
    """name( a, b ) on procedure statements whose dummy list opens and closes on the line"""
    out = []
    for line in lines:
        segs, comment = split_code(line)[:2]
        if any(is_s for is_s, _ in segs):
            out.append(line)
            continue
        code = ''.join(t for _, t in segs)
        m = PROC.match(code)
        if not m or code.lstrip().lower().startswith('end'):
            out.append(line)
            continue
        k = m.end()
        while k < len(code) and code[k] in ' \t':
            k += 1
        if k >= len(code) or code[k] != '(':
            out.append(line)
            continue
        depth, j = 0, k
        while j < len(code):
            depth += {'(': 1, ')': -1}.get(code[j], 0)
            if depth == 0:
                break
            j += 1
        inner = code[k + 1:j]
        if j >= len(code) or not inner.strip():
            out.append(line)
            continue
        code = code[:k + 1] + ' ' + inner.strip() + ' ' + code[j:]
        out.append(code + comment)
    return out


INTERFACE = re.compile(r'^\s*(abstract\s+)?interface\b', re.I)
END_INTERFACE = re.compile(r'^\s*end\s*interface\b', re.I)
AFTER_PROC = re.compile(r'^\s*(end\s*(module|submodule|program)\b|contains\b|#)', re.I)


def separate_procedures(lines):
    """one blank line after each procedure under contains, and after each interface body inside an interface
    block, that another statement or comment of the same scope follows"""
    out, depth = [], 0
    for k, line in enumerate(lines):
        out.append(line)
        flat = ''.join(t for is_s, t in split_code(line)[0] if not is_s)
        if INTERFACE.match(flat):
            depth += 1
        elif END_INTERFACE.match(flat):
            depth = max(0, depth - 1)
        if not END_PROC.match(flat.rstrip()) or k + 1 >= len(lines):
            continue
        following = lines[k + 1]
        if not following.strip() or AFTER_PROC.match(following):
            continue
        # the last body of an interface block is followed by its end interface, never a blank line
        if depth and END_INTERFACE.match(following):
            continue
        out.append('')
    return out


MODULE_CONTAINS = re.compile(r'^contains\s*$', re.I)
MODULE_END_BLOCK = re.compile(r'^end\s*(interface\b|type\s+(\w+))', re.I)


def separate_module_blocks(lines):
    """the blank lines around a module-level contains and after a module-level type or interface block"""
    out = []
    for k, line in enumerate(lines):
        following = lines[k + 1] if k + 1 < len(lines) else ''
        if MODULE_CONTAINS.match(line):
            if out and out[-1].strip():
                out.append('')
            out.append(line)
            if following.strip():
                out.append('')
            continue
        out.append(line)
        m = MODULE_END_BLOCK.match(line)
        if not m or not following.strip() or MODULE_CONTAINS.match(following):
            continue
        if m.group(2) and re.match(r'^\s*type\s*\(\s*' + m.group(2) + r'\s*\)', following, re.I):
            continue
        out.append('')
    return out


def proof_form(lines):
    form, quote = [], None
    for line in lines:
        s = line.lstrip()
        if s.startswith(('#', '!')) or not s:
            form.append(line.strip())      # --case-indent moves whole-line comments with their block
            continue
        segs, comment, quote = split_code(line, quote)
        code = ''.join(t if is_s else re.sub(r'\s+', '', t) for is_s, t in segs)
        code = re.sub(r'^(end(subroutine|function|type))\w*$', r'\1', code, flags=re.I)
        form.append((code, comment.rstrip()))
    return form


INNER_CONTAINS = re.compile(r'^\s+contains\s*$', re.I)
TYPE_OPEN = re.compile(r'^\s*type\b(?!\s*\()(?!\s+is\b)', re.I)
TYPE_CLOSE = re.compile(r'^\s*end\s*type\b', re.I)


def separate_inner_contains(lines):
    """the blank lines around a contains inside a procedure; a contains of a derived type (indented, holding
    its type-bound procedures) is left as written, and a module-level contains is handled by separate_module_blocks"""
    out, in_type = [], False
    for k, line in enumerate(lines):
        flat = ''.join(t for is_s, t in split_code(line)[0] if not is_s)
        if TYPE_CLOSE.match(flat):
            in_type = False
        elif TYPE_OPEN.match(flat):
            in_type = True
        if not in_type and INNER_CONTAINS.match(flat):
            if out and out[-1].strip():
                out.append('')
            out.append(line)
            if k + 1 < len(lines) and lines[k + 1].strip():
                out.append('')
            continue
        out.append(line)
    return out


def restyle(text, ends_only=False, case_indent=False):
    lines = text.split('\n')
    if case_indent:
        new = indent_case_arms(lines)
    elif ends_only:
        new = name_ends(lines)
    else:
        new = separate_inner_contains(separate_module_blocks(separate_procedures(align_declarations(
            separate_continued_parameters(space_dummy_lists(name_ends(restyle_spacing(lines))))))))
        new = [l if l.strip() else '' for l in new]
        # never two blank lines in a row
        new = [l for k, l in enumerate(new) if l or k == 0 or new[k - 1]]
    old_form = [f for f, l in zip(proof_form(lines), lines) if l.strip()]
    new_form = [f for f, l in zip(proof_form(new), new) if l.strip()]
    if old_form != new_form:
        bad = [k + 1 for k, (a, b) in enumerate(zip(old_form, new_form)) if a != b][:5]
        raise SystemExit('internal error: tokens changed at non-blank lines ' + str(bad))
    return '\n'.join(new)


def main(argv):
    if '--help' in argv or '-h' in argv:
        print(__doc__)
        return 0
    unknown = [a for a in argv if a.startswith('-') and a not in ('--check', '--ends-only', '--case-indent', '--tree')]
    if unknown:
        sys.stderr.write('restyle_fortran.py: unknown option %s (see --help); nothing was changed\n'
                         % ', '.join(unknown))
        return 2
    check = '--check' in argv
    ends_only = '--ends-only' in argv
    case_indent = '--case-indent' in argv
    files = [a for a in argv if not a.startswith('--')]
    if '--tree' in argv:
        root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        files += sorted(os.path.relpath(os.path.join(d, f), root) for top in ('src', 'test')
                        for d, _, names in os.walk(os.path.join(root, top))
                        for f in names if f.endswith(('.f90', '.F90')))
        os.chdir(root)
    if not files:
        raise SystemExit(__doc__)
    changed = 0
    for path in files:
        text = open(path).read()
        try:
            new = restyle(text, ends_only, case_indent)
        except SystemExit as err:
            raise SystemExit(f'{path}: {err}')
        if new != text:
            changed += 1
            print(('would restyle: ' if check else 'restyled: ') + path)
            if not check:
                open(path, 'w').write(new)
    return 1 if (check and changed) else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
