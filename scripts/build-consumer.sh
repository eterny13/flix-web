#!/bin/sh
# Exercise the published package boundary: build both candidate .fpkg files,
# mount them in a separate project and run that project's HTTP server.
# No candidate release or merged source tree is required.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FLIX_JAR="${FLIX_JAR:-/tmp/flix-web-ci/flix.jar}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/flix-web-consumer.XXXXXX")"
SRV=""
cleanup() {
    if [ -n "$SRV" ]; then
        kill "$SRV" 2>/dev/null || true
        wait "$SRV" 2>/dev/null || true
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [ ! -f "$FLIX_JAR" ]; then
    mkdir -p "$(dirname "$FLIX_JAR")"
    curl -fsSL --retry 2 -o "$FLIX_JAR" \
        https://github.com/flix/flix/releases/download/v0.81.0/flix.jar
fi
FLIX_JAR="$(cd "$(dirname "$FLIX_JAR")" && pwd)/$(basename "$FLIX_JAR")"

version_of() {
    sed -nE 's/^version[[:space:]]*=[[:space:]]*"([0-9]+\.[0-9]+\.[0-9]+)".*/\1/p' \
        "$1/flix.toml" | head -n 1
}
digest() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1"
    else
        shasum -a 256 "$1"
    fi | awk '{print $1}'
}

CORE="$ROOT/packages/flix-web-core"
JDK="$ROOT/packages/flix-web-jdk"
CORE_VERSION="$(version_of "$CORE")"
JDK_VERSION="$(version_of "$JDK")"
test -n "$CORE_VERSION"
test -n "$JDK_VERSION"

echo "=== Build candidate packages (core $CORE_VERSION, jdk $JDK_VERSION) ==="
(cd "$CORE" && java -jar "$FLIX_JAR" build-pkg)
(cd "$JDK" && java -jar "$FLIX_JAR" build-pkg)

# A disposable project-local package cache is in the exact layout created by
# Flix's GitHub resolver. Pin content hashes to the just-built candidates.
# An older transitive core manifest may also be fetched from its release.
cd "$WORK"
mkdir src
printf '[lock]\nversion = 1\n' > packages.lock
cache_package() {
    dir="$1"; pkg="$2"; version="$3"
    dest="lib/github/eterny13/$pkg/$version"
    base="$dest/$pkg-$version"
    mkdir -p "$dest"
    cp "$dir/flix.toml" "$base.toml"
    cp "$dir/artifact/package.fpkg" "$base.fpkg"
    {
        printf '\n[packages."github:eterny13/%s"."%s"]\n' "$pkg" "$version"
        printf 'toml    = "sha256:%s"\n' "$(digest "$base.toml")"
        printf 'fpkg    = "sha256:%s"\n' "$(digest "$base.fpkg")"
    } >> packages.lock
}
cache_package "$CORE" flix-web-core "$CORE_VERSION"
cache_package "$JDK" flix-web-jdk "$JDK_VERSION"

cat > flix.toml <<EOF
[package]
version = "0.0.0"
flix = "0.81.0"

[dependencies]
"github:eterny13/flix-web-core" = { version = "$CORE_VERSION", mount = "core", security = "plain" }
"github:eterny13/flix-web-jdk" = { version = "$JDK_VERSION", mount = "jdk", security = "unrestricted" }
EOF
cat > src/Main.flix <<'FLIX'
use core::Web.Route.{Route, get, group}
use core::Web.Response.ok
use core::Web.Request.queryParam
use jdk::serve
use jdk::serveOn

def routes(): List[Route] =
    group("/api",
        get("/health", _ -> ok("mounted-consumer-ready")) ::
        get("/query", req -> ok(
            Option.getWithDefault("", queryParam("q", req)) + "/" +
            Option.getWithDefault("", queryParam("lang", req)))) :: Nil)

// Compile against both documented entry points. Only the loopback/ephemeral
// variant is run in the fixture so that CI cannot conflict with another app.
pub def serveWithDefaults(): Unit \ IO = serve(8080, routes())

def main(): Unit \ IO = serveOn("127.0.0.1", 0, routes())
FLIX

echo "=== Mounted consumer compile ==="
java -jar "$FLIX_JAR" check
# Confirm the resolver retained exactly the candidate artifacts.
cmp "$CORE/artifact/package.fpkg" \
    "lib/github/eterny13/flix-web-core/$CORE_VERSION/flix-web-core-$CORE_VERSION.fpkg"
cmp "$JDK/artifact/package.fpkg" \
    "lib/github/eterny13/flix-web-jdk/$JDK_VERSION/flix-web-jdk-$JDK_VERSION.fpkg"

echo "=== Mounted consumer HTTP ==="
java -jar "$FLIX_JAR" run > server.log 2>&1 &
SRV=$!
PORT=""
i=0
while [ "$i" -lt 60 ]; do
    kill -0 "$SRV" 2>/dev/null || break
    PORT="$(sed -nE 's/^Listening on port ([0-9]+) \(Ctrl-C to stop\)$/\1/p' server.log | head -n 1)"
    if [ -n "$PORT" ]; then
        if curl -fsS --noproxy '*' --connect-timeout 2 --max-time 5 \
            "http://127.0.0.1:$PORT/api/health" > ready.txt 2>/dev/null &&
            [ "$(cat ready.txt)" = "mounted-consumer-ready" ]; then
            break
        fi
    fi
    PORT=""
    sleep 2
    i=$((i + 1))
done
if [ -z "$PORT" ] || ! kill -0 "$SRV" 2>/dev/null; then
    echo "FAIL: mounted server did not become ready" >&2
    cat server.log >&2
    exit 1
fi

check() {
    method="$1"; path="$2"; want_status="$3"; want_body="$4"
    code="$(curl -sS --noproxy '*' --connect-timeout 2 --max-time 5 \
        -X "$method" -D headers.txt -o body.txt -w '%{http_code}' \
        "http://127.0.0.1:$PORT$path")"
    actual="$(cat body.txt)"
    if [ "$code" != "$want_status" ] || [ "$actual" != "$want_body" ]; then
        echo "FAIL: $method $path -> $code '$actual' (expected $want_status '$want_body')" >&2
        cat server.log >&2
        exit 1
    fi
    echo "OK: $method $path -> $code"
}
check GET /api/health 200 mounted-consumer-ready
check GET /health 404 '{"error":"Not Found"}'
head_code="$(curl -sS --noproxy '*' --connect-timeout 2 --max-time 5 \
    --head -D headers.txt -o /dev/null -w '%{http_code}' \
    "http://127.0.0.1:$PORT/api/health")"
if [ "$head_code" != 200 ] || ! grep -qi '^Content-Type: text/plain' headers.txt; then
    echo "FAIL: HEAD /api/health -> $head_code (expected 200 with text/plain)" >&2
    cat headers.txt >&2
    exit 1
fi
echo "OK: HEAD /api/health -> 200"
check GET /api/absent 404 '{"error":"Not Found"}'
check POST /api/health 405 '{"error":"Method Not Allowed"}'
if ! grep -qi '^Allow: GET, HEAD' headers.txt; then
    echo "FAIL: 405 response lacks expected Allow header" >&2
    cat headers.txt >&2
    exit 1
fi
check GET '/api/query?q=what?next&lang=ja' 200 'what?next/ja'
check GET '/api/query?q=a%26b%3Dc%3Fd&lang=ja' 200 'a&b=c?d/ja'

echo "=== mounted consumer: ALL OK ==="
