#!/usr/bin/env python3
"""Link-time search path for the indirect dependencies of a CUDA MLX."""

import os
import re
import subprocess
import sys


def link_path(library, listing):
    # A compiler with a sysroot can miss the system driver and BLAS. The
    # driver's directory can also hold a libstdc++ too old for MLX. Keep
    # the loader's C++ runtime and toolkit ahead of those system libraries.
    compiler, toolkit, other = [], [], []
    for line in listing.splitlines():
        match = re.match(r'\s*(\S+) => (/.+) \(0x[0-9a-fA-F]+\)\s*$', line)
        if not match:
            continue
        name, path = match.groups()
        directory = os.path.dirname(os.path.normpath(path))
        if name.startswith('libstdc++.'):
            compiler.append(directory)
        elif name.startswith(('libnvrtc.', 'libcudnn.')):
            toolkit.append(directory)
        else:
            other.append(directory)
    paths = [os.path.dirname(library)] + compiler + toolkit + other
    return os.pathsep.join(dict.fromkeys(paths))


def self_test():
    # The system directories appear first in ldd on a Pixi build. A missing
    # driver is handled separately by the build-only stub, never by the loader.
    listing = """\
        linux-vdso.so.1 (0x1000)
        libopenblas.so.0 => /usr/lib64/libopenblas.so.0 (0x2000)
        libnvrtc.so.13 => /tool kit/lib/libnvrtc.so.13 (0x3000)
        libcudnn.so.9 => /tool kit/lib/./libcudnn.so.9 (0x4000)
        libstdc++.so.6 => /env/lib/libstdc++.so.6 (0x5000)
        /lib64/ld-linux-x86-64.so.2 (0x6000)
    """
    for driver, suffix in [('not found', ''), ('/driver/libcuda.so.1 (0x7000)', ':/driver')]:
        actual = link_path('/mlx/lib/libmlx.so', listing + 'libcuda.so.1 => ' + driver)
        if actual != '/mlx/lib:/env/lib:/tool kit/lib:/usr/lib64' + suffix:
            sys.exit('cuda_link_path: unexpected indirect library search order: ' + actual)


if __name__ == '__main__':
    if sys.argv[1:] == ['--self-test']:
        self_test()
    else:
        mlx = os.path.abspath(sys.argv[1])
        print(link_path(mlx, subprocess.check_output(['ldd', mlx], text=True)))
