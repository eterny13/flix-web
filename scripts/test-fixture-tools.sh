#!/bin/sh
# Offline fixture tool checks. No compiler or network access is required.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/flix-fixture-tools.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/bin"

cat > "$WORK/bin/curl" <<'CURL'
#!/bin/sh
while [ "$#" -gt 0 ]; do
    if [ "$1" = "-o" ]; then out="$2"; shift 2; else shift; fi
done
printf 'incomplete' > "$out"
[ "$FAKE_CURL_MODE" != fail ] || exit 7
# The final path must remain unpublished until the download succeeds.
[ ! -e "$FAKE_JAR" ] || exit 8
printf 'complete' > "$out"
CURL
chmod +x "$WORK/bin/curl"

cd "$WORK"
export PATH="$WORK/bin:$PATH"
export FAKE_JAR="$WORK/relative dir/flix.jar"
export FAKE_CURL_MODE=fail
if sh "$ROOT/scripts/resolve-flix-jar.sh" "relative dir/flix.jar" > result 2> err; then
    echo "FAIL: a failed download reported success" >&2
    exit 1
fi
[ ! -e "$FAKE_JAR" ]
[ -z "$(ls -A "$(dirname "$FAKE_JAR")")" ]
echo "OK: failed download leaves no partial jar or temporary file"

export FAKE_CURL_MODE=ok
result="$(sh "$ROOT/scripts/resolve-flix-jar.sh" "relative dir/flix.jar")"
[ "$result" = "$(cd "relative dir" && pwd)/flix.jar" ]
[ "$(cat "$result")" = complete ]
echo "OK: successful download is atomically published at an absolute path"

export FAKE_CURL_MODE=fail
cached="$(sh "$ROOT/scripts/resolve-flix-jar.sh" "relative dir/flix.jar")"
[ "$cached" = "$result" ] && [ "$(cat "$cached")" = complete ]
echo "OK: existing jar is reused without contacting the downloader"

for invalid in -1 65536 abc '1;8'; do
    if PORT="$invalid" sh "$ROOT/scripts/build-integration.sh" > result 2> err; then
        echo "FAIL: invalid port $invalid accepted" >&2
        exit 1
    fi
    grep -Fq 'PORT must be between 0 and 65535' err
done
echo "OK: invalid ports are rejected before starting the fixture"
