#!/usr/bin/env python3
"""ab_table.py <root> [<root> ...]: each run_workflow.sh out directory under the roots, its modes' per-invocation
headlines (seconds a pass), the headline, the spread and the largest resident size, from BENCH/WORKFLOW_SUMMARY.md;
and the profile stages' rows (the slowest part's seconds) from BENCH/WORKFLOW_SUMMARY.tsv"""
import os, re, sys
for root in sys.argv[1:]:
    for d in sorted(os.listdir(root)):
        md = os.path.join(root, d, 'BENCH', 'WORKFLOW_SUMMARY.md')
        if not os.path.isfile(md):
            continue
        for line in open(md):
            m = re.match(r'^\| (cpu|gpu) \| (\d+) \| ([^|]+) \| ([^|]+) \| ([^|]+) \| ([^|]+) \| ([^|]+) \|', line)
            if m:
                print('%-22s %s n=%s each=[%s] headline=%s spread=%s rss=%s' % (d, m.group(1), m.group(2), m.group(3).strip(),
                      m.group(4).strip(), m.group(5).strip(), m.group(7).strip()))
        tsv = os.path.join(root, d, 'BENCH', 'WORKFLOW_SUMMARY.tsv')
        for line in open(tsv):
            f = line.rstrip('\n').split('\t')
            if len(f) > 6 and f[4].startswith('stage '):
                print('%-22s     %-28s cpu %-10s gpu %s' % (d, f[4], f[5], f[6]))
