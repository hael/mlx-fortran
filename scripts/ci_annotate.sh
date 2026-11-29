#!/usr/bin/env bash
# ci_annotate TITLE [FILE] and ci_gate_failures LOG: what the CI job scripts say about a failure where a hosted
# runner shows it without a sign-in. A run's logs need one; its annotations do not.

# ci_annotate TITLE [FILE]: on a hosted runner (GITHUB_ACTIONS) an error annotation titled TITLE (no comma or
# colon: they end a workflow command's property) holding FILE's lines, or standard input's without FILE, at most
# 40 lines of 200 characters; elsewhere it prints nothing
ci_annotate() {
    local body
    body=$(cat ${2:+"$2"} 2>/dev/null | head -n 40 | cut -c1-200 \
        | awk 'BEGIN { ORS = "" } { gsub(/%/, "%25"); gsub(/\r/, "%0D"); if (NR > 1) print "%0A"; print }')
    [[ -n "${GITHUB_ACTIONS:-}" ]] || return 0
    echo "::error title=$1::${body:-no detail}"
}

# ci_gate_failures LOG: the count of failed assertions in a ctest transcript, its failed entries, and every failed
# assertion under the line printed before it, which holds the number it was judged by
ci_gate_failures() {
    echo "$(grep -c '^FAIL: ' "$1") lines of FAIL in the transcript"
    awk '/Test +#[0-9]+: .*\*\*\*/ { print; next }
         /^FAIL: / { if (prev != "" && prev !~ /^FAIL: /) print prev; print }
         { prev = $0 }' "$1"
}
