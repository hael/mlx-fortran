#!/usr/bin/env python3
"""parts_table.py <runs dir>: the profile=parts rows of every invocation (run_parts.sh directory), each row the
slowest part's seconds, the invocations side by side per setting (name less its trailing _<k>)"""
import glob, os, re, sys
from collections import OrderedDict
table = OrderedDict()
for d in sorted(glob.glob(os.path.join(sys.argv[1], '*'))):
    if not os.path.isdir(d):
        continue
    setting, k = re.match(r'(.*)_(\d+)$', os.path.basename(d)).groups()
    rows = OrderedDict()
    for f in sorted(glob.glob(os.path.join(d, 'part_*', 'BENCH', '*.txt'))):
        for line in open(f):
            m = re.match(r'^(parts .*?|median pass \(s\)) *: *([-0-9.Ee+]+)', line)
            if m:
                rows.setdefault(m.group(1), []).append(float(m.group(2)))
    table.setdefault(setting, OrderedDict())[k] = rows
for setting, inv in table.items():
    print('## ' + setting + '  (invocations ' + ', '.join(inv) + '; slowest part)')
    names = list(next(iter(inv.values())).keys())
    for n in names:
        print('  %-58s %s' % (n, '  '.join('%.4g' % max(r[n]) for r in inv.values() if n in r)))
