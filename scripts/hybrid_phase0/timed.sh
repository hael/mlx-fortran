#!/bin/bash
# timed.sh <tag> <outroot> <cmd...>: one timed step with the machine's state recorded before and after
# (decision 12: launch at once, uptime before and after, the environment's OMP_*/MLX_*/CUDA_* variables, the thermal
# state (macOS: pmset -g therm; Linux: the card's temperature, utilization and memory from nvidia-smi, where there is
# one), the processes above 5 % CPU). Writes <outroot>/<tag>.state and runs the command with its output in
# <outroot>/<tag>.log. macOS and Linux.
set -u; TAG=$1; OUT=$2; shift 2; mkdir -p "$OUT"; S="$OUT/$TAG.state"
OS=$(uname -s)
state() { echo "## $1 $(date '+%Y-%m-%d %H:%M:%S %Z')"; echo "uptime: $(uptime)"; echo "env:"
          env | grep -E '^(OMP_|MLX_|KMP_|GOMP_|CUDA_)' | sort
          if [ "$OS" = Darwin ]; then
              echo "pmset -g therm:"; pmset -g therm 2>&1 | sed 's/^/  /'
              echo "processes above 5 % CPU:"; ps -Ao pcpu,pid,user,comm -r | awk 'NR==1 || $1+0 > 5' | head -20 | sed 's/^/  /'
          else
              echo "nvidia-smi (card, temperature C, utilization %, memory used, memory total):"
              if command -v nvidia-smi > /dev/null 2>&1; then
                  nvidia-smi --query-gpu=name,temperature.gpu,utilization.gpu,memory.used,memory.total \
                      --format=csv,noheader 2>&1 | sed 's/^/  /'
              else
                  echo "  none (no nvidia-smi on this host)"
              fi
              echo "processes above 5 % CPU:"
              ps -Ao pcpu,pid,user,comm --sort=-pcpu | awk 'NR==1 || $1+0 > 5' | head -20 | sed 's/^/  /'
          fi; }
{ echo "# command: $*"; state before; } > "$S"
"$@" > "$OUT/$TAG.log" 2>&1; rc=$?
{ state after; echo "rc=$rc"; } >> "$S"
echo "$TAG rc=$rc"; exit $rc
