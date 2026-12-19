#!/usr/bin/env bash
# mlxf_python [interpreter]: check a named Python or find a Python 3.7 or newer on PATH: python3 when it is
# one, else the newest python3.N on PATH (Red Hat Enterprise Linux 8: python3 is 3.6, with python3.11 beside it).

mlxf_python() {
    local c d
    local candidates=("${1:-}")
    if [[ -z "${1:-}" ]]; then
        candidates=(python3 $(IFS=:; for d in $PATH; do ls "$d" 2>/dev/null; done | grep -E '^python3\.[0-9]+$' | sort -u -t. -k2,2nr))
    fi
    for c in "${candidates[@]}"; do
        if "$c" -c 'import sys; sys.exit(sys.version_info < (3, 7))' > /dev/null 2>&1; then
            printf '%s\n' "$c"
            return 0
        fi
    done
    printf '%s: no Python 3.7 or newer at %s\n' "${0##*/}" "${1:-PATH (python3 or python3.N)}" >&2
    return 1
}
