#!/bin/sh
# Resolve a local Flix jar to an absolute path. Download atomically so
# concurrent fixtures cannot mistake an incomplete transfer for a jar.
set -eu

jar="${1:-/tmp/flix-web-ci/flix.jar}"
tmp=""
cleanup() {
    if [ -n "$tmp" ]; then rm -f "$tmp"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [ ! -f "$jar" ]; then
    mkdir -p "$(dirname "$jar")"
    tmp="$(mktemp "$jar.XXXXXX")"
    echo "Downloading flix.jar 0.81.0 to $jar ..." >&2
    curl -fsSL --retry 2 -o "$tmp" "https://github.com/flix/flix/releases/download/v0.81.0/flix.jar"
    mv -f "$tmp" "$jar"
    tmp=""
fi
printf '%s/%s\n' "$(cd "$(dirname "$jar")" && pwd)" "$(basename "$jar")"
