#!/usr/bin/env bash
# Exercise the CUDA driver's plan on any host, without a toolkit, a build or a GPU.
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export MLXC_ROOT="$scratch"
mkdir "$scratch/test"
touch "$scratch/test/mlxf_test_exec"
chmod +x "$scratch/test/mlxf_test_exec"
uname() { echo Linux; }
nproc() { echo 1; }
nvidia-smi() { return 1; }
export -f uname nproc nvidia-smi

plan() { bash scripts/cuda_session.sh --plan "$@"; }
check_steps() {
    local expected="$1" output actual
    shift
    output=$(plan "$@")
    actual=$(printf '%s\n' "$output" | awk '{print $1}' | uniq | paste -sd, -)
    if [[ "$actual" != "$expected" ]]; then
        echo "cuda_session $*: expected $expected, got $actual" >&2
        exit 1
    fi
}
check_steps build,E1 --gate
check_steps build,E1,fetched --gate tier=full
check_steps build,E1,fetched tier=full
check_steps gate release="$scratch"
check_steps gate,fetched release="$scratch" tier=full
check_steps fetched steps=fetched release="$scratch"
status=0
plan --gate steps=build > "$scratch/conflict" 2>&1 || status=$?
if [[ $status -ne 2 ]] || ! grep -q -- '--gate.*steps=' "$scratch/conflict"; then
    echo "cuda_session: expected a usage error for --gate with steps=" >&2
    exit 1
fi
echo 'check_cuda_session: plans and conflicting options passed'
