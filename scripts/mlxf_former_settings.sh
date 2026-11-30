# scripts/mlxf_former_settings.sh -- sourced: refuses a run that still sets a setting the script once read from
# the environment.
#
#   mlxf_former_settings <script> <NAME> <what replaces it> [<NAME> <what replaces it> ...]
#
# A script's settings are its arguments. A name that was a setting before is not read any more, and a caller who
# still sets it (an old command line, a habit) would get a default instead of what was asked: another
# configuration built, another executable timed. Such a run stops with the argument to use; nothing is taken from
# the variable. Returns 1 when a name is set, 0 otherwise.
mlxf_former_settings() {
    local script="$1" name status=0
    shift
    while [ $# -ge 2 ]; do
        name="$1"
        if [ -n "${!name+set}" ]; then
            echo "$script: $name is set and is not read any more: $2" >&2
            status=1
        fi
        shift 2
    done
    return $status
}
