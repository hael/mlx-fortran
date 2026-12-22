#!/usr/bin/env python3
"""check_kernel_cache.py -- MLX's cache of compiled CUDA kernels across processes, and the call that names it.

usage: check_kernel_cache.py TEST_EXEC [MLX_RECORD] [--races N] [--keep]

TEST_EXEC is mlxf_test_exec; its sub-suites kernel_cache_k, kernel_cache_k2, kernel_cache_call and kernel_cache_env
(area core, run only by name) are the members, each started here as a process of its own in a directory under the
current one. The two probe kernels K and K' have one name and one signature and differ in their arithmetic; a
member prints its result and its Fortran reference, and this script says which reference a result must equal.

The call (every session):
  call   mlx_set_kernel_cache_dir as a process's first call: its refusals, the directory it makes for the user
         alone, its refusal once the library was used; on CUDA the probe's entry lies in the directory it named
  env    with a directory named in the environment, the call keeps it
The cache (a CUDA MLX whose record MLX_RECORD, <prefix>/mlxf_deps.txt, names the kernel-cache patch, and a GPU):
  off    no directory named: K and K' give their references, and no file of the probe is written anywhere
  cold   an empty directory: K's reference; one whole entry, no temporary file
  warm   a second process: the same result, and the entry is the same file, not written again
  read   K' 's entry under K's name: K's process gives the reference of K', so the entry is what runs
  bytes  the compiled code of K' in K's entry (the sizes right, the hash wrong), and K's entry cut in half: K's
         reference, and a whole entry afterwards
  names  an entry that lists no kernel, and an empty file: K's reference, and a whole entry afterwards
  nvrtc  K' 's entry under K's name for another NVRTC version: not read; two entries afterwards
  nodir  a directory that does not exist, and one that cannot be written: K's reference, exit status 0
  race   six processes started together on an empty directory, N times (--races, default 2; a session's
         acceptance runs 10): every process gives K's reference; one whole entry, no temporary file
A recorded Metal build has only the two call checks. Elsewhere a SKIP line explains unavailable cache steps.

The members' environment is this process's without MLX_PTX_CACHE_DIR (MLX's variable), which each step sets or
leaves unset; the off step also points TMPDIR at an empty directory, since MLX's default cache lies under it.
--keep leaves the working directory (kernel_cache.<random>) in place; it is also kept when a check fails.
exit status: 0 every check passed, 1 a check failed, 2 usage. Python 3.7 or newer, standard library only.
"""
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor

VARIABLE = 'MLX_PTX_CACHE_DIR'
BASE_FILE = 'kernel_cache_base.txt'
PROBE = 'custom_kernel_mlxf_test_cache_probe_'
PATCH = 'kernel-cache.patch'
# an entry: the compiled code, the kernels' names (one "name<tab>mangled name" a line), then the magic and three
# 64-bit words in the machine's order: the size of the code, the size of the names, FNV-1a of the code and names
MAGIC = b'MLXKC001'
FOOTER = len(MAGIC) + 24
PARTIES = 6


def fnv1a64(data):
    h = 14695981039346656037
    for byte in data:
        h = ((h ^ byte) * 1099511628211) & 0xFFFFFFFFFFFFFFFF
    return h


def split_entry(data):
    """(code, names) of a whole entry, or None"""
    if len(data) <= FOOTER or data[-FOOTER:-24] != MAGIC:
        return None
    code_size, names_size, digest = struct.unpack('=QQQ', data[-24:])
    body = data[:-FOOTER]
    if code_size == 0 or code_size + names_size != len(body) or fnv1a64(body) != digest:
        return None
    if b'\t' not in body[code_size:]:
        return None
    return body[:code_size], body[code_size:]


def join_entry(code, names, digest_of=None):
    """an entry of code and names; its hash is that of digest_of where given (a wrong one, on purpose)"""
    body = code + names
    digest = fnv1a64(body if digest_of is None else digest_of)
    return body + MAGIC + struct.pack('=QQQ', len(code), len(names), digest)


def read(path):
    with open(path, 'rb') as f:
        return f.read()


def place(path, data):
    """data as the file path, whole at once"""
    with open(path + '.placing', 'wb') as f:
        f.write(data)
    os.replace(path + '.placing', path)


def entries(directory):
    try:
        return sorted(n for n in os.listdir(directory) if n.endswith('.ptx'))
    except OSError:
        return []


def temporaries(directory):
    return sorted(n for n in os.listdir(directory) if n.startswith('tmp.'))


def probe_files(root):
    found = []
    for d, _, files in os.walk(root):
        found += [os.path.join(d, n) for n in files if PROBE in n]
    return found


def fresh(work, name, mode=0o700):
    d = os.path.join(work, name)
    os.mkdir(d, mode)
    return d


class Member:
    """one process of a member: its exit status, output, and the result and reference it printed"""

    def __init__(self, exe, suite, cwd, env):
        os.makedirs(cwd, exist_ok=True)
        with open(os.path.join(cwd, BASE_FILE), 'w') as f:
            f.write(cwd + '\n')
        self.process = subprocess.Popen([exe, 'test=unit_core', 'suite=' + suite], cwd=cwd, env=env,
                                        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
        self.suite = suite

    def wait(self):
        self.out = self.process.communicate()[0]
        self.rc = self.process.returncode
        self.result = self.oracle = None
        for line in self.out.splitlines():
            if line.startswith('KERNEL_CACHE RESULT '):
                self.result = line.split()[2]
            elif line.startswith('KERNEL_CACHE ORACLE '):
                self.oracle = line.split()[2]
        return self


class Session:
    def __init__(self, exe, work):
        self.exe = exe
        self.work = work
        self.env = {k: v for k, v in os.environ.items() if k != VARIABLE}
        self.count = 0
        self.failed = 0
        self.runs = 0

    def start(self, suite, name, cache=None, tmp=None):
        env = dict(self.env)
        if cache is not None:
            env[VARIABLE] = cache
        if tmp is not None:
            env['TMPDIR'] = tmp
        self.runs += 1
        return Member(self.exe, suite, os.path.join(self.work, 'run_' + name), env)

    def run(self, suite, name, cache=None, tmp=None):
        return self.start(suite, name, cache, tmp).wait()

    def report(self, checks):
        for ok, what, detail in checks:
            self.count += 1
            if ok:
                print('    ok    ' + what)
            else:
                self.failed += 1
                print('    FAIL  ' + what)
                if detail:
                    print('\n'.join('          ' + line for line in detail.splitlines()[-25:]))


def gives(member, reference, what):
    """the check that a member exited 0 with the reference as its result"""
    ok = member.rc == 0 and reference is not None and member.result == reference
    detail = '' if ok else 'exit status %d, result %s\n%s' % (member.rc, member.result, member.out)
    return (ok, what, detail)


def whole_after(directory, what):
    """the check that the directory holds one whole entry of the probe and no temporary file"""
    if not os.path.isdir(directory):
        return False, what, 'missing cache directory: ' + directory
    names = entries(directory)
    ok = len(names) == 1 and names[0].startswith(PROBE) and not temporaries(directory)
    ok = ok and split_entry(read(os.path.join(directory, names[0]))) is not None
    return (ok, what, '' if ok else 'the directory holds: ' + ' '.join(sorted(os.listdir(directory))))


def cache_patched(record):
    """Return eligibility and reason. None means the record identifies the Metal backend."""
    if not record or not os.path.isfile(record):
        return False, 'the MLX in use has no record (mlxf_deps.txt): not built by scripts/build_mlx_deps.sh'
    with open(record, 'r', encoding='utf-8', errors='replace') as f:
        lines = f.read().splitlines()
    if not any(line.startswith('CUDA ') for line in lines):
        if 'Metal ON' in lines:
            return None, 'Metal backend, the disk cache applies only to CUDA'
        return False, 'the MLX in use is not a CUDA build'
    if not any(line.startswith('patches ') and PATCH in line for line in lines):
        return False, 'the MLX in use was built without the kernel-cache patch (%s)' % record
    return True, ''


def replaced_entry(session, r0, name, entry_name, data, what):
    """K run on a directory holding data as its entry: K's reference, and a whole entry afterwards"""
    d = fresh(session.work, name)
    place(os.path.join(d, entry_name), data)
    m = session.run('kernel_cache_k', name, cache=d)
    return [gives(m, r0, what + ': K gives its reference'),
            whole_after(d, what + ': the entry is whole afterwards')]


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    races, keep = 2, False
    options = [a for a in sys.argv[1:] if a.startswith('--')]
    k = 0
    while k < len(options):
        if options[k] == '--keep':
            keep = True
        elif options[k].startswith('--races='):
            races = int(options[k].split('=', 1)[1])
        else:
            print(__doc__.split('\n\n')[1], file=sys.stderr)
            return 2
        k += 1
    if not 1 <= len(args) <= 2 or races < 1:
        print(__doc__.split('\n\n')[1], file=sys.stderr)
        return 2
    exe = os.path.abspath(args[0])
    record = os.path.abspath(args[1]) if len(args) == 2 else ''
    t0 = time.time()
    work = tempfile.mkdtemp(prefix='kernel_cache.', dir=os.getcwd())
    session = Session(exe, work)
    patched, why_not = cache_patched(record)

    # ---- the call's members, and the first processes of the cache steps, together -------------------------
    env_dir = os.path.join(work, 'run_env', 'env')
    os.makedirs(env_dir, 0o700)
    started = {'call': session.start('kernel_cache_call', 'call'),
               'env': session.start('kernel_cache_env', 'env', cache=env_dir)}
    if patched:
        cold, cold2 = fresh(work, 'cold'), fresh(work, 'cold2')
        off_tmp, off_tmp2 = fresh(work, 'off_tmp'), fresh(work, 'off_tmp2')
        started['off'] = session.start('kernel_cache_k', 'off', tmp=off_tmp)
        started['off2'] = session.start('kernel_cache_k2', 'off2', tmp=off_tmp2)
        started['cold'] = session.start('kernel_cache_k', 'cold', cache=cold)
        started['cold2'] = session.start('kernel_cache_k2', 'cold2', cache=cold2)
    done = {name: member.wait() for name, member in started.items()}

    print('kernel_cache: the call')
    for name, what in (('call', 'the call as a process\'s first, with no directory in the environment'),
                       ('env', 'the call with a directory named in the environment')):
        m = done[name]
        session.report([(m.rc == 0, what + ' (member kernel_cache_%s)' % name, m.out)])
    if patched is None:
        print('    ' + why_not)
        return finish(session, keep, t0)
    if patched and done['off'].result is None and done['off'].rc == 0:
        patched, why_not = False, 'no GPU opens in this session'
    if not patched:
        print('    SKIP: the cache steps (off, cold, warm, read, bytes, names, nvrtc, nodir, race): ' + why_not)
        return finish(session, keep, t0)
    session.report([whole_after(os.path.join(work, 'run_call', 'made', 'deeper', 'cache'),
                                'the directory the call named holds the probe\'s entry')])

    # ---- off and cold --------------------------------------------------------------------------------
    print('kernel_cache: the cache')
    off, off2 = done['off'], done['off2']
    r0, r0_other = off.oracle, off2.oracle
    stray = probe_files(off_tmp) + probe_files(off_tmp2)
    session.report([
        gives(off, r0, 'off: K gives its reference with no directory named'),
        gives(off2, r0_other, 'off: K\' gives its reference with no directory named'),
        (r0 is not None and r0 != r0_other, 'off: the two references differ', ''),
        (not stray, 'off: no file of the probe is written with no directory named', '\n'.join(stray)),
        gives(done['cold'], r0, 'cold: K gives its reference on an empty directory'),
        whole_after(cold, 'cold: the directory holds one whole entry and no temporary file'),
        gives(done['cold2'], r0_other, 'cold: K\' gives its reference on an empty directory'),
        whole_after(cold2, 'cold: K\' leaves one whole entry too')])
    if session.failed:
        return finish(session, keep, t0)
    entry_name, entry2_name = entries(cold)[0], entries(cold2)[0]
    entry_path = os.path.join(cold, entry_name)
    entry, entry2 = read(entry_path), read(os.path.join(cold2, entry2_name))
    code, names = split_entry(entry)
    code2, _ = split_entry(entry2)
    session.report([(entry_name != entry2_name, 'cold: the two kernels of one name have entries of two names', '')])

    # ---- the steps on K's entry, each in a directory of its own -----------------------------------------
    def warm_then_read():
        before = os.stat(entry_path)
        m = session.run('kernel_cache_k', 'warm', cache=cold)
        after = os.stat(entry_path)
        same = (read(entry_path) == entry and before.st_ino == after.st_ino
                and before.st_mtime_ns == after.st_mtime_ns and len(entries(cold)) == 1)
        checks = [gives(m, r0, 'warm: a second process gives K\'s reference'),
                  (same, 'warm: the entry is the same file, not written again', '')]
        place(entry_path, entry2)
        m = session.run('kernel_cache_k', 'read', cache=cold)
        checks.append(gives(m, r0_other, 'read: with the entry of K\' under its name, K gives the reference of K\''))
        return checks

    def wrong_code():
        if len(code2) == len(code):
            data, how = join_entry(code2, names, digest_of=code + names), 'the code of K\' in K\'s entry'
        else:
            flipped = bytearray(code)
            flipped[len(code) // 2] ^= 0xFF
            data, how = join_entry(bytes(flipped), names, digest_of=code + names), 'one byte of K\'s code changed'
        return replaced_entry(session, r0, 'bytes', entry_name, data, 'bytes: ' + how)

    def foreign_nvrtc():
        d = fresh(work, 'nvrtc')
        foreign = re.sub(r'_nvrtc\d+\.\d+\.ptx$', '_nvrtc99.9.ptx', entry_name)
        place(os.path.join(d, foreign), entry2)
        m = session.run('kernel_cache_k', 'nvrtc', cache=d)
        return [(foreign != entry_name, 'nvrtc: an entry\'s name ends with the NVRTC version', entry_name),
                gives(m, r0, 'nvrtc: an entry named for another NVRTC version is not read'),
                (len(entries(d)) == 2, 'nvrtc: K\'s own entry is written beside it', ' '.join(entries(d)))]

    def no_directory():
        m = session.run('kernel_cache_k', 'missing', cache=os.path.join(work, 'missing', 'cache'))
        checks = [gives(m, r0, 'nodir: a directory that does not exist costs a compile, not an error')]
        d = fresh(work, 'readonly', 0o500)
        m = session.run('kernel_cache_k', 'readonly', cache=d)
        checks.append(gives(m, r0, 'nodir: a directory that cannot be written costs a compile, not an error'))
        if os.geteuid() != 0:
            checks.append((not os.listdir(d), 'nodir: nothing is written into it', ' '.join(os.listdir(d))))
        os.chmod(d, 0o700)
        return checks

    steps = [
        warm_then_read,
        wrong_code,
        lambda: replaced_entry(session, r0, 'cut', entry_name, entry[:len(entry) // 2], 'bytes: K\'s entry cut in half'),
        lambda: replaced_entry(session, r0, 'nonames', entry_name, join_entry(code, b''),
                               'names: an entry that lists no kernel'),
        lambda: replaced_entry(session, r0, 'empty', entry_name, b'', 'names: an empty file as the entry'),
        foreign_nvrtc,
        no_directory]
    with ThreadPoolExecutor(max_workers=len(steps)) as pool:
        for checks in list(pool.map(lambda step: step(), steps)):
            session.report(checks)

    # ---- six processes at once on an empty directory ---------------------------------------------------
    for r in range(races):
        d = fresh(work, 'race%d' % r)
        members = [session.start('kernel_cache_k', 'race%d_%d' % (r, p), cache=d) for p in range(PARTIES)]
        members = [m.wait() for m in members]
        bad = [m for m in members if m.rc != 0 or m.result != r0]
        detail = '\n'.join('exit status %d, result %s' % (m.rc, m.result) for m in bad)
        session.report([
            (not bad, 'race %d: %d processes started together all give K\'s reference' % (r + 1, PARTIES), detail),
            whole_after(d, 'race %d: one whole entry and no temporary file' % (r + 1))])
    return finish(session, keep, t0)


def finish(session, keep, t0):
    seconds = time.time() - t0
    if session.failed:
        print('FAIL: kernel_cache (%d of %d checks failed, %d processes, %.1f s); kept: %s'
              % (session.failed, session.count, session.runs, seconds, session.work))
        return 1
    if keep:
        print('kept: ' + session.work)
    else:
        shutil.rmtree(session.work, ignore_errors=True)
    print('PASS: kernel_cache (%d checks, %d processes, %.1f s)' % (session.count, session.runs, seconds))
    return 0


if __name__ == '__main__':
    sys.exit(main())
