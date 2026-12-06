#!/usr/bin/env python3
"""workflow_summary.py -- the summary of scripts/run_workflow.sh: the toy's CPU route against the GPU, stage by stage.

    scripts/workflow_summary.py OUT

Reads every record of OUT/BENCH/WORKFLOW_<NAME>_<MODE>_BENCH_PART<p>.txt (mlxf_test_bench_io's layout: a header
line, `label : value` lines) and writes OUT/BENCH/WORKFLOW_SUMMARY.md and WORKFLOW_SUMMARY.tsv. The records of one
invocation (the parts of one run_parts.sh call, by their `invocation` line) make its headline: the seconds from the
first part's go to the last part's end of its timed passes, over the passes. A mode's headline is the median of its
invocations' and its spread their largest relative difference ((max - min) / min); a stage's seconds are the slowest
part's in the profile pass. The ratio is the CPU's seconds over the GPU's. A CPU record whose MLX peak is not 0, or
whose status is not ok, is refused: it is listed and left out, and the exit status is 1.
Flags, reported and never gated: a stage whose rate on the CPU route at one part with 10 threads is less than
WEAK_SCALING times its rate with 1 thread ("weak scaling"; needs invocations at nparts=1 with nthr=1 and nthr=10; the
rate is the stage's `units <stage>` over its seconds where both records give them, as for a workflow whose work
grows with the threads, else one over its seconds);
a toy's own stage (TOY_STAGES), with a second headline without it; a stage whose thread-seconds per unit exceed its record's reference (`reference <stage>`, already three times the
reference cost; "slow baseline" and the ratio); a workflow without references says so. A mode whose spread exceeds
WORKFLOW_SPREAD is marked. A workflow that one process runs with all the threads of a setting (ONE_PROCESS) is
listed under nparts=1 and that thread count, with a line that says so. Each invocation also gets its summed median rate, every part's work over its median pass,
summed over the parts (scripts/run_parts.sh's sum_median column). A record with a `form` line (the
workflow match's form of a row) is a setting of its own, its form shown beside the size; so is a record with a
`plan` line (how the CPU route's padded cubes were planned: estimate or measure) or a `pcg_iters` line (the
connected chain's PCG iterations) or a `phase` line (the chain or its parts' phase) or a `refine` line (the map
path of match and the chain) or a `screen` line (match's disk case), each shown beside the size.
The connected chain's mode with the GPU (hybrid) stands in the GPU's column.
Python 3.7 or newer, standard library only.
"""
import glob
import os
import re
import sys

HEADER = '*** BENCHMARK RECORD ***'
# the spread allowed between a mode's invocations: twice the spread measured on the M5 Ultra for the gridding
# insertion's workflow at three parts (that workflow is gone; its spread stands as the allowance), and not under 2 %
WORKFLOW_SPREAD = 0.023
# a stage scales weakly when 10 threads give less than this many times the rate of one
WEAK_SCALING = 6.0
SCALING_THREADS = 10
# stages that are a toy's own work rather than the computation SIMPLE's workflow spends its time on: flagged, and a
# second headline leaves them out (the pass's seconds less the stage's)
# (none now: the particles' memoization, once the toy's direct transform, runs through FFTW as SIMPLE's does)
TOY_STAGES = {}
# the workflows scripts/run_workflow.sh runs as one process with nparts x nthr threads (one step of a job)
ONE_PROCESS = {'pcg', 'hybrid'}
FILE_RE = re.compile(r'^WORKFLOW_[A-Z0-9_]+_(CPU|GPU|HYBRID)_BENCH_PART\d+\.txt$')


def read_records(path):
    """the records of a file, each a dict of its labels (a label's first value) and its stage lines in order"""
    recs, cur = [], None
    with open(path, encoding='utf-8', errors='replace') as h:
        for line in h:
            line = line.rstrip('\n')
            if line.strip() == HEADER:
                cur = {'_stages': [], '_file': os.path.basename(path)}
                recs.append(cur)
                continue
            if cur is None or ' : ' not in line:
                continue
            label, value = line.split(' : ', 1)
            label, value = label.strip(), value.strip()
            if label.startswith('stage '):
                cur['_stages'].append((label[6:], seconds_of(value)))
            if label not in cur:
                cur[label] = value
    return recs


def seconds_of(value):
    try:
        return float(value.split()[0])
    except (ValueError, IndexError):
        return float('nan')


def num(rec, label, default=float('nan')):
    try:
        return float(rec.get(label, '').split()[0])
    except (ValueError, IndexError):
        return default


def refusal(rec):
    """why a record cannot be used, or ''"""
    if rec.get('status', 'ok') != 'ok':
        return rec.get('status')
    if rec.get('mode') == 'cpu' and num(rec, 'MLX peak (B)', 0.0) != 0.0:
        return 'mode=cpu with an MLX peak of %s B' % rec.get('MLX peak (B)')
    return ''


def setting(rec):
    """(workflow, size, nparts, nthr); a record with a `form` line (match's form of a row) carries it in the size,
    "88h200 form=pairs keep=10", so that a record without one groups as before; `cell form` is in records written
    before the cell= key went (mlx-fortran's map path reads the origin's best from the row since SIMPLE a8b82df33)"""
    size = rec.get('size', '?')
    if 'form' in rec:
        size = '%s form=%s' % (size, rec['form'])
    for key in ('plan', 'pcg_iters', 'phase', 'refine', 'screen', 'cell form'):
        if key in rec:
            size = '%s %s=%s' % (size, key, rec[key])
    return (rec.get('workflow', '?'), size, int(num(rec, 'nparts', 0)), int(num(rec, 'nthr', 0)))


def invocations(recs):
    """{(setting, mode): {invocation: [records]}}"""
    out = {}
    for r in recs:
        mode = r.get('mode', '?')
        key = (setting(r), 'gpu' if mode == 'hybrid' else mode)
        out.setdefault(key, {}).setdefault(r.get('invocation', '?'), []).append(r)
    return out


def headline(parts):
    passes = num(parts[0], 'passes', 0.0)
    go = min(num(p, 'go clock (s)') for p in parts)
    end = max(num(p, 'timed end (s)') for p in parts)
    return (end - go) / passes if passes > 0 else float('nan')


def median_rate(parts):
    """the parts' work over their median passes, summed, or nan"""
    total = 0.0
    for p in parts:
        med = num(p, 'median pass (s)')
        work = num(p, 'work')
        if not (med == med and work == work and med > 0):
            return float('nan')
        total += work / med
    return total


def stages(parts):
    """the stages in order, each the slowest part's profile seconds"""
    names = [s for s, _ in parts[0]['_stages']]
    return [(s, max(dict(p['_stages']).get(s, float('nan')) for p in parts)) for s in names]


def median(xs):
    xs = sorted(xs)
    n = len(xs)
    if n == 0:
        return float('nan')
    return xs[n // 2] if n % 2 else 0.5 * (xs[n // 2 - 1] + xs[n // 2])


def spread(xs):
    return (max(xs) - min(xs)) / min(xs) if len(xs) > 1 and min(xs) > 0 else 0.0


def collect(out_dir):
    recs, refused = [], []
    for path in sorted(glob.glob(os.path.join(out_dir, 'BENCH', 'WORKFLOW_*_BENCH_PART*.txt'))):
        if not FILE_RE.match(os.path.basename(path)):
            continue
        for r in read_records(path):
            why = refusal(r)
            if why:
                refused.append((r['_file'], r.get('invocation', '?'), why))
            else:
                recs.append(r)
    return recs, refused


def summarise(inv):
    """{setting: {mode: {'heads': [...], 'stages': {stage: [...]}, 'order': [...], 'k': [...], 'peak': .., 'rss': ..}}}"""
    table = {}
    for (st, mode), byk in inv.items():
        m = table.setdefault(st, {}).setdefault(mode, {'heads': [], 'stages': {}, 'order': [], 'k': [],
                                                        'peak': 0.0, 'rss': 0.0, 'refs': {}, 'units': {},
                                                        'rates': [], 'unit': ''})
        for k in sorted(byk, key=lambda x: (len(x), x)):
            parts = byk[k]
            m['k'].append(k)
            m['heads'].append(headline(parts))
            m['rates'].append(median_rate(parts))
            m['unit'] = ' '.join(parts[0].get('work', '').split()[1:])
            for s, secs in stages(parts):
                if s not in m['stages']:
                    m['order'].append(s)
                m['stages'].setdefault(s, []).append(secs)
            m['peak'] = max(m['peak'], sum(num(p, 'MLX peak (B)', 0.0) for p in parts))
            m['rss'] = max(m['rss'], max(num(p, 'peak resident (B)', 0.0) for p in parts))
            for p in parts:
                for label, value in p.items():
                    # a record that says it has no reference cost gives no number
                    if label.startswith('reference ') and seconds_of(value) == seconds_of(value):
                        m['refs'][label[10:]] = seconds_of(value)
                    if label.startswith('units '):
                        m['units'].setdefault(label[6:], []).append(seconds_of(value))
    return table


def flags(table, st, stage, cpu):
    """the flags of a stage of a setting's CPU route"""
    out = []
    wf, size = st[0], st[1]
    one = table.get((wf, size, 1, 1), {}).get('cpu')
    ten = table.get((wf, size, 1, SCALING_THREADS), {}).get('cpu')
    if one and ten and stage in one['stages'] and stage in ten['stages']:
        t1, t10 = median(one['stages'][stage]), median(ten['stages'][stage])
        u1, u10 = max(one['units'].get(stage, [0.0])), max(ten['units'].get(stage, [0.0]))
        gain = (t1 / t10) * (u10 / u1 if u1 > 0 and u10 > 0 else 1.0) if t10 > 0 else float('nan')
        if gain < WEAK_SCALING:
            out.append('weak scaling (%.2f)' % gain)
    if cpu and stage in cpu['refs'] and stage in cpu['units']:
        units = max(cpu['units'][stage])
        cost = median(cpu['stages'][stage]) * st[3] / units if units > 0 else float('nan')
        ref = cpu['refs'][stage]
        if ref > 0 and cost > ref:
            out.append('slow baseline (%.2f of the reference)' % (cost / ref))
    return out


def fmt(x, f='%.4g'):
    return f % x if x == x else '-'


def write_summary(out_dir, table, refused):
    md = ['# The workflows: the toy\'s CPU route and the GPU, in the same setting', '',
          'Times in seconds per pass (the headline: from the first part\'s go to the last part\'s end of its timed '
          'passes, over the passes; the median of the invocations). A stage\'s seconds are the slowest part\'s in '
          'the profile pass. The ratio is CPU over GPU. The CPU pass is the toy\'s own CPU route; the GPU pass adds '
          'the one GPU, shared by the parts. Times never pass or fail.', '']
    tsv = ['\t'.join(['workflow', 'size', 'nparts', 'nthr', 'row', 'cpu_s', 'gpu_s', 'ratio', 'cpu_invocations',
                      'gpu_invocations', 'cpu_spread', 'gpu_spread', 'flags'])]
    for st in sorted(table):
        modes = table[st]
        cpu, gpu = modes.get('cpu'), modes.get('gpu')
        wf, size, np_, nt = st
        md += ['## %s, size=%s, nparts=%d, nthr=%d' % (wf, size, np_, nt), '']
        if wf in ONE_PROCESS and np_ == 1:
            md += ['One process with all the threads of the setting: `nparts=3 nthr=10` is run as `nparts=1 nthr=30`.',
                   '']
        md += ['| Mode | Invocations | Per pass (s), each | Headline (s) | Spread | MLX peak, summed (B) | '
               'Largest resident (B) |', '| --- | --- | --- | --- | --- | --- | --- |']
        for name, m in (('cpu', cpu), ('gpu', gpu)):
            if not m:
                continue
            sp = spread(m['heads'])
            mark = ' (beyond %.1f %%)' % (100 * WORKFLOW_SPREAD) if sp > WORKFLOW_SPREAD else ''
            md.append('| %s | %d | %s | %s | %.2f %%%s | %.0f | %.0f |' % (
                name, len(m['heads']), ', '.join(fmt(h) for h in m['heads']), fmt(median(m['heads'])), 100 * sp,
                mark, m['peak'], m['rss']))
        md.append('')
        for name, m in (('cpu', cpu), ('gpu', gpu)):
            if m:
                md.append('Summed median rate, %s: %s %s per second (each invocation: every part\'s work over its '
                          'median pass, summed over the parts).' % (name, ', '.join('%.5g' % r for r in m['rates']),
                                                                    m['unit']))
                tsv.append('\t'.join([wf, size, str(np_), str(nt), 'rate ' + name, '', '', '', '', '', '', '',
                                      ' '.join('%.6g' % r for r in m['rates'])]))
        md.append('')
        hc = median(cpu['heads']) if cpu else float('nan')
        hg = median(gpu['heads']) if gpu else float('nan')
        ratio = hc / hg if hc == hc and hg == hg and hg > 0 else float('nan')
        md += ['| Stage | CPU (s) | GPU (s) | CPU / GPU | Flags |', '| --- | --- | --- | --- | --- |']
        order = (cpu or gpu)['order']
        no_ref = cpu is not None and not cpu['refs']
        for s in order:
            c = median(cpu['stages'][s]) if cpu and s in cpu['stages'] else float('nan')
            g = median(gpu['stages'][s]) if gpu and s in gpu['stages'] else float('nan')
            r = c / g if c == c and g == g and g > 0 else float('nan')
            fl = flags(table, st, s, cpu)
            if (wf, s) in TOY_STAGES:
                fl.append('toy stage: ' + TOY_STAGES[(wf, s)])
            md.append('| %s | %s | %s | %s | %s |' % (s, fmt(c), fmt(g), fmt(r, '%.2f'), '; '.join(fl) or ''))
            tsv.append('\t'.join([wf, size, str(np_), str(nt), 'stage ' + s, fmt(c), fmt(g), fmt(r, '%.4g'),
                                  str(len(cpu['heads']) if cpu else 0), str(len(gpu['heads']) if gpu else 0),
                                  '', '', '; '.join(fl)]))
        md += ['| **headline** | %s | %s | **%s** | |' % (fmt(hc), fmt(hg), fmt(ratio, '%.2f'))]
        toy = [s for s in order if (wf, s) in TOY_STAGES]
        if toy and cpu and gpu:
            tc = hc - sum(median(cpu['stages'][s]) for s in toy if s in cpu['stages'])
            tg = hg - sum(median(gpu['stages'][s]) for s in toy if s in gpu['stages'])
            tr = tc / tg if tg > 0 else float('nan')
            md.append('| **headline without the toy stage** | %s | %s | **%s** | |' % (fmt(tc), fmt(tg), fmt(tr, '%.2f')))
            tsv.append('\t'.join([wf, size, str(np_), str(nt), 'headline without the toy stage', fmt(tc), fmt(tg),
                                  fmt(tr, '%.4g'), '', '', '', '', ', '.join(toy)]))
        md.append('')
        if no_ref:
            md += ['No reference cost per thread is in hand for this workflow at this size.', '']
        tsv.append('\t'.join([wf, size, str(np_), str(nt), 'headline', fmt(hc), fmt(hg), fmt(ratio, '%.4g'),
                              str(len(cpu['heads']) if cpu else 0), str(len(gpu['heads']) if gpu else 0),
                              fmt(spread(cpu['heads']), '%.4f') if cpu else '',
                              fmt(spread(gpu['heads']), '%.4f') if gpu else '', '']))
    if refused:
        md += ['## Refused records', '', '| File | Invocation | Why |', '| --- | --- | --- |']
        md += ['| %s | %s | %s |' % r for r in refused]
        md.append('')
    with open(os.path.join(out_dir, 'BENCH', 'WORKFLOW_SUMMARY.md'), 'w', encoding='utf-8') as h:
        h.write('\n'.join(md))
    with open(os.path.join(out_dir, 'BENCH', 'WORKFLOW_SUMMARY.tsv'), 'w', encoding='utf-8') as h:
        h.write('\n'.join(tsv) + '\n')


def main(argv):
    if len(argv) < 2 or not os.path.isdir(os.path.join(argv[1], 'BENCH')):
        print(__doc__.split('\n\n')[1], file=sys.stderr)
        return 2
    out_dir = argv[1]
    recs, refused = collect(out_dir)
    table = summarise(invocations(recs))
    write_summary(out_dir, table, refused)
    for r in refused:
        print('workflow_summary: refused %s (invocation %s): %s' % r, file=sys.stderr)
    return 1 if refused else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
