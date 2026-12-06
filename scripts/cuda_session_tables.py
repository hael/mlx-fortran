#!/usr/bin/env python3
"""The tables of a scripts/cuda_session.sh directory, from the logs its steps left.

usage: cuda_session_tables.py all <out> [<benchmarks dir>]   TABLES.md of every step that ran, to stdout
       cuda_session_tables.py near <E6 dir> [margin]          the kernel pairs whose ratio lies within margin (a
                                                              fraction, default 0.15) of acceptance 4's 1.30, or
                                                              that have no ratio: one name a line

Tables: E2 the cost of crossing the bus; E3's, E8's and rows' series, parts sharing the card; E6 the kernel twins with
acceptance 4's verdict; E8 the record's stages against the newest M5 and M2 records of benchmarks/ (the M5's stage
seconds scaled to this host's work a part). A step that did not run gives no table. Python 3.7, the standard
library only. Times never pass or fail."""
import datetime
import glob
import os
import re
import statistics
import sys

KEEP = 1.30
NEAR = 0.15


def num(s):
    try:
        return float(s.strip())
    except ValueError:
        return None


def lines(path):
    try:
        with open(path, errors='replace') as f:
            return f.read().splitlines()
    except OSError:
        return []


def fmt(x):
    return '-' if x is None else '%.4g' % x


def table(head, rows):
    out = ['| ' + ' | '.join(head) + ' |', '|' + ' --- |' * len(head)]
    out += ['| ' + ' | '.join(str(c) for c in r) + ' |' for r in rows]
    return '\n'.join(out) + '\n'


# ---- E2: the cost of crossing the bus ----
def costs(out):
    rows = {}
    pat = re.compile(r'^\s+(.+?) \[(cpu|gpu)\]: median +([0-9.E+-]+) us')
    cold = re.compile(r'^\s+cold: (.+?) +([0-9.E+-]+) us')
    for path in sorted(glob.glob(os.path.join(out, 'E2', 'user_costs*.log'))):
        dev = None
        for line in lines(path):
            m = re.match(r'== bench_user_costs on the (cpu|gpu)', line)
            if m:
                dev = m.group(1)
            m = pat.match(line)
            if m:
                rows.setdefault((m.group(1), m.group(2)), []).append(m.group(3))
            m = cold.match(line)
            if m and dev:
                rows.setdefault((m.group(1), dev), []).append(m.group(2))
    if not rows:
        return ''
    body = [[case, dev, ', '.join(v)] for (case, dev), v in sorted(rows.items(), key=lambda kv: (kv[0][1], kv[0][0]))]
    return '## E2: the cost of crossing the bus (median us, each invocation)\n\n' + \
        table(['Case', 'Device', 'Each invocation'], body)


# ---- E3, E8 and rows: parts sharing the card ----
def series_rows(path):
    rows = lines(path)
    if not rows:
        return []
    head = rows[0].split('\t')
    col = {h: i for i, h in enumerate(head)}
    out = []
    for r in rows[1:]:
        c = r.split('\t')
        get = lambda name: c[col[name]] if name in col and col[name] < len(c) else ''
        rate = next((get(h) for h in head if h.startswith('sum_median_')), '')
        np_ = get('nparts')
        peak = num(get('device_parts_peak_B') or '')
        pred = num(get('predicted_device_parts_B') or '')
        out.append([np_, get('status'), rate or '-',
                    '-' if not peak else '%.2f' % (peak / 1e9),
                    '-' if not pred else '%.2f' % (pred / 1e9)])
    return out


def series(out):
    text = ''
    paths = sorted(glob.glob(os.path.join(out, 'E3', '*_mps_*.tsv'))) + \
        sorted(glob.glob(os.path.join(out, 'E8', 'series_*', 'series', '*.tsv'))) + \
        sorted(glob.glob(os.path.join(out, 'rows', 'match_*', 'series', '*.tsv')))
    for path in paths:
        rows = series_rows(path)
        if rows:
            text += '### %s\n\n' % os.path.relpath(path, out)
            text += table(['Parts', 'Status', 'Summed median rate', 'Card, the parts (GB)', 'Predicted (GB)'], rows)
            text += '\n'
    return ('## E3, E8, rows: parts sharing the card\n\n' + text) if text else ''


# ---- E6: the kernel twins ----
def polar_cells(path):
    d = {}
    for line in lines(path):
        m = re.search(r'B\+\w+ B=(\d+) R=(\d+) wall= *[-0-9.]+ s, *([-0-9.E+]+) pairs/s.*: timed', line)
        if m:
            d[(m.group(1), m.group(2))] = float(m.group(3))
    return d


def first(path, pattern):
    for line in lines(path):
        m = re.search(pattern, line)
        if m:
            return float(m.group(1))
    return None


# each pair: its name, the graph form's and the fused form's log stem, and how a rate is read (higher is faster)
PAIRS = [
    ('K1 tail', 'polar_tail_graph', 'polar_tail_metal', 'cells'),
    ('K2 gather', 'projector_graph', 'projector_fused', r'median pass +([0-9.]+) s'),
    ('K3 pair list', 'neigh_route', 'neigh_pairs', r'([0-9.E+]+) listed pairs/s'),
    ('K5 pose evaluation', 'cartft_graph', 'cartft_fused', r'evaluations per s +([0-9.E+]+)'),
]


def rates(e6, stem, how):
    """the rates of a form's invocations, in order (a seconds figure is inverted)"""
    out = []
    for k in (1, 2):
        path = os.path.join(e6, '%s_%d.log' % (stem, k))
        if not os.path.exists(path):
            continue
        if how == 'cells':
            out.append(polar_cells(path))
        else:
            v = first(path, how)
            if v is not None:
                out.append(1.0 / v if 'pass' in how else v)
    return out


def ratio(e6, pair):
    """fused over graph (the median over the cells for K1), the invocations used, the two forms' spreads and the
    cells (0 for a pair without cells)"""
    name, g, f, how = pair
    gr, fr = rates(e6, g, how), rates(e6, f, how)
    if not gr or not fr:
        return None, 0, None, 0
    if how == 'cells':
        keys = [c for c in gr[0] if all(c in x for x in gr + fr)]
        if not keys:
            return None, 0, None, 0
        rs = [sum(x[c] for x in fr) / sum(x[c] for x in gr) for c in keys]
        spread = max(abs(x[c] - y[c]) / max(x[c], y[c]) for x, y in ((gr[0], gr[-1]), (fr[0], fr[-1]))
                     for c in keys)
        return statistics.median(rs), min(len(gr), len(fr)), spread, len(keys)
    r = sum(fr) / len(fr) / (sum(gr) / len(gr))
    spread = max(abs(x[0] - x[-1]) / max(x) for x in (gr, fr))
    return r, min(len(gr), len(fr)), spread, 0


def verdict(r, n, spread, cells):
    if r is None:
        return 'no ratio'
    if cells == 1:
        # the card check's one cell watches the kernel; acceptance 4 reads the whole grid
        return 'one cell: %s there, not the verdict' % ('at or above 1.30' if r >= KEEP else 'below 1.30')
    if n >= 2 and spread is not None and spread > abs(r - KEEP) / KEEP:
        return 'undecided (a third invocation)'
    return 'kept' if r >= KEEP else 'below 1.30'


def kernels(out):
    e6 = os.path.join(out, 'E6')
    rows = []
    for pair in PAIRS:
        r, n, spread, cells = ratio(e6, pair)
        if r is None and n == 0:
            continue
        rows.append([pair[0], fmt(r), n, '-' if (spread is None or n < 2) else '%.1f %%' % (100 * spread),
                     verdict(r, n, spread, cells)])
    if not rows:
        return ''
    return ('## E6: the kernel twins (fused over graph, one process; acceptance 4 keeps at 1.30)\n\n' +
            table(['Kernel', 'Fused / graph', 'Invocations', 'Spread', 'Verdict'], rows))


def near(e6, margin):
    for pair in PAIRS:
        r, _, _, _ = ratio(e6, pair)
        if r is None or abs(r - KEEP) <= margin * KEEP:
            print(pair[0])


# ---- E8: the record's stages against the Macs' ----
def sections(path):
    """{(workflow, nparts): ({stage: (cpu, gpu)}, gpu work a part)} of a workflow summary or a benchmarks/ record"""
    out, key, got = {}, None, {}
    head = re.compile(r'^## (\w+), size=bench[^,]*, nparts=(\d+), nthr=(\d+)')
    row = re.compile(r'^\| (\*\*headline\*\*|\w+) \| ([^|]+) \| ([^|]+) \|')
    for line in lines(path):
        m = head.match(line)
        if m:
            key = (m.group(1), int(m.group(2)))
            out[key] = [{}, None]
            got[key] = [None, None]
            continue
        if line.startswith('## '):
            key = None
        if key is None:
            continue
        m = re.match(r'^Summed median rate, gpu: ([0-9.e+-]+)', line)
        if m:
            got[key][0] = float(m.group(1))
        m = re.match(r'^\| gpu \| [^|]+\| [^|]+\| ([0-9.e+-]+) \|', line)
        if m:
            got[key][1] = float(m.group(1))
        if None not in got[key]:
            out[key][1] = got[key][0] * got[key][1] / key[1]
        m = row.match(line)
        if m and m.group(1) not in ('Stage', 'Mode', 'cpu', 'gpu'):
            out[key][0][m.group(1).strip('*')] = (num(m.group(2)), num(m.group(3)))
    return out


def newest(bench, prefix):
    """the benchmarks/ record of a machine with the latest date in its name (MonDD_YY or DDmon_YY)"""
    best = (None, None)
    for path in glob.glob(os.path.join(bench, prefix + '_*.md')):
        tag = os.path.basename(path)[len(prefix) + 1:-3]
        for form in ('%b%d_%y', '%d%b_%y'):
            try:
                d = datetime.datetime.strptime(tag, form)
            except ValueError:
                continue
            if best[0] is None or d > best[0]:
                best = (d, path)
    return best[1]


def stages(out, bench):
    if not bench:
        return ''
    m5, m2 = newest(bench, 'M5'), newest(bench, 'M2')
    s5 = sections(m5) if m5 else {}
    s2 = sections(m2) if m2 else {}
    one = lambda secs, wf: next(((k, v) for k, v in secs.items() if k[0] == wf), (None, [{}, None]))
    text = ''
    for path in sorted(glob.glob(os.path.join(out, 'E8', 'workflows_*', 'BENCH', 'WORKFLOW_SUMMARY.md'))):
        for (wf, np_), (st, work) in sorted(sections(path).items()):
            k5, (st5, work5) = one(s5, wf)
            _, (st2, _) = one(s2, wf)
            scale = (work / work5) if (work and work5) else None
            rows = []
            for name, (cpu, gpu) in st.items():
                g5 = st5.get(name, (None, None))[1]
                g2 = st2.get(name, (None, None))[1]
                s = g5 * scale if (g5 is not None and scale) else None
                flags = [f for f, hit in (('cpu', gpu is not None and cpu is not None and gpu > cpu),
                                          ('m5', gpu is not None and s is not None and gpu > s)) if hit]
                rows.append([name, fmt(cpu), fmt(gpu), fmt(g5), fmt(s), fmt(g2), ', '.join(flags)])
            text += '### %s at %d parts (%s; the M5 at %s parts)\n\n' % (wf, np_, os.path.relpath(path, out),
                                                                       k5[1] if k5 else '-')
            text += table(['Stage', 'CPU here (s)', 'GPU here (s)', 'M5 GPU (s)', 'M5 at this work (s)',
                           'M2 GPU (s)', 'Flags'], rows) + '\n'
    if not text:
        return ''
    return ('## E8: the record\'s stages against the Macs\' (%s, %s; flags: cpu, the card slower than this host\'s '
            'CPU; m5, slower than the M5 at this work a part)\n\n' % (m5 and os.path.basename(m5),
                                                                     m2 and os.path.basename(m2)) + text)


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == 'all':
        out = sys.argv[2]
        bench = sys.argv[3] if len(sys.argv) > 3 else None
        parts = [costs(out), series(out), kernels(out), stages(out, bench)]
        print('# The session\'s tables (%s)\n' % os.path.basename(os.path.abspath(out)))
        print('\n'.join(p for p in parts if p) or 'No step left a table.')
    elif len(sys.argv) >= 3 and sys.argv[1] == 'near':
        near(sys.argv[2], float(sys.argv[3]) if len(sys.argv) > 3 else NEAR)
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
