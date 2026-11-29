#!/bin/bash
# timed.sh <tag> <outroot> <cmd...>: one timed step with the machine's state recorded before and after
# (decision 12: launch at once, uptime before and after, the environment's OMP_*/MLX_* variables, pmset -g therm,
# the processes above 5 % CPU). Writes <outroot>/<tag>.state and runs the command with its output in <outroot>/<tag>.log.
set -u; TAG=$1; OUT=$2; shift 2; mkdir -p "$OUT"; S="$OUT/$TAG.state"
state() { echo "## $1 $(date '+%Y-%m-%d %H:%M:%S %Z')"; echo "uptime: $(uptime)"; echo "env:"; env | grep -E '^(OMP_|MLX_|KMP_|GOMP_)' | sort
          echo "pmset -g therm:"; pmset -g therm 2>&1 | sed 's/^/  /'
          echo "processes above 5 % CPU:"; ps -Ao pcpu,pid,user,comm -r | awk 'NR==1 || $1+0 > 5' | head -20 | sed 's/^/  /'; }
{ echo "# command: $*"; state before; } > "$S"
"$@" > "$OUT/$TAG.log" 2>&1; rc=$?
{ state after; echo "rc=$rc"; } >> "$S"
echo "$TAG rc=$rc"; exit $rc
