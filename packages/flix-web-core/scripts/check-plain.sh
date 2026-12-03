#!/bin/sh
# check-plain.sh — Step 1 guard for the plain core.
# The plain core (src/Web/) must not reach outside Flix:
# no Java imports, no IO effect, no unsafe, no unchecked casts.
# Comment lines (///) are ignored. This is a grep-level guard only.
# Real enforcement comes from publishing the core as a separate
# `plain` package (see spec); inside one project, Flix treats
# our own code as unrestricted.
set -eu
cd "$(dirname "$0")/.."
fail=0
for pat in 'import com\.' 'import java\.' 'import sun\.' '\bIO\b' 'unsafe' 'unchecked_cast'; do
    if grep -rnE "$pat" src/Web/ | grep -v '///'; then
        echo "check-plain: forbidden pattern '$pat' found in src/Web/" >&2
        fail=1
    fi
done
if [ "$fail" -ne 0 ]; then
    echo "check-plain: FAILED" >&2
    exit 1
fi
echo "check-plain: OK (src/Web/ has no Java import / IO / unsafe / unchecked_cast)"
