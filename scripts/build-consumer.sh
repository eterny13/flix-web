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

FLIX_JAR="$(sh "$ROOT/scripts/resolve-flix-jar.sh" "$FLIX_JAR")"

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
use core::Web.Route.{Route, get, post, group}
use core::Web.Response.{ok, mk, binary, addHeader}
use core::Web.Request.{queryParam, body, optionalInt32QueryParam, optionalBoolQueryParam}
use jdk::serve
use jdk::serveOn

def routes(): List[Route] =
    group("/api",
        get("/health", _ -> ok("mounted-consumer-ready")) ::
        get("/query", req -> ok(
            Option.getWithDefault("", queryParam("q", req)) + "/" +
            Option.getWithDefault("", queryParam("lang", req)))) ::
        get("/utf8", _ -> ok("日本語")) ::
        post("/echo", req -> ok(body(req))) ::
        get("/binary", _ -> binary("application/octet-stream", 0i8 :: 127i8 :: -1i8 :: Nil)) ::
        get("/headers", _ -> addHeader("Set-Cookie", "b=2", addHeader("Set-Cookie", "a=1", ok("cookies")))) ::
        get("/empty", _ -> ok("")) ::
        get("/empty-binary", _ -> binary("application/octet-stream", Nil)) ::
        get("/framing", _ -> addHeader("Transfer-Encoding", "chunked",
            addHeader("Content-Length", "999", ok("日本語")))) ::
        get("/products", req -> match optionalInt32QueryParam("limit", req) {
            case Err(r) => r
            case Ok(v) => match optionalBoolQueryParam("archived", req) {
                case Err(r) => r
                case Ok(a) => ok("limit=${Option.getWithDefault(20,v)}; archived=${Option.getWithDefault(false,a)}")
            }
        }) ::
        get("/no-content", _ -> mk(204, "text/plain", "must-not-leak")) ::
        get("/reset-content", _ -> mk(205, "text/plain", "must-not-leak")) ::
        get("/not-modified", _ -> mk(304, "text/plain", "must-not-leak")) :: Nil)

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
    shift 4
    rm -f body.txt
    code="$(curl -sS --noproxy '*' --connect-timeout 2 --max-time 5 \
        -X "$method" -D headers.txt -o body.txt -w '%{http_code}' \
        "$@" "http://127.0.0.1:$PORT$path")"
    # curl may not create an output file for a response with no body.
    test -f body.txt || : > body.txt
    printf '%s' "$want_body" > expected.txt
    if [ "$code" != "$want_status" ] || ! cmp -s body.txt expected.txt; then
        actual="$(cat body.txt)"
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

# Real wire assertions through public mounted APIs; pure unit tests alone
# cannot verify UTF-8 encoding, raw bytes or repeated HTTP header fields.
check GET /api/utf8 200 '日本語'
if ! tr -d '\r' < headers.txt | grep -qi '^Content-Length: 9$'; then
    echo "FAIL: UTF-8 Content-Length must be the byte count (9)" >&2
    cat headers.txt >&2
    exit 1
fi
check POST /api/echo 200 'アリス' --data-binary 'アリス'
binary_code="$(curl -sS --noproxy '*' --connect-timeout 2 --max-time 5 \
    -D headers.txt -o body.txt -w '%{http_code}' \
    "http://127.0.0.1:$PORT/api/binary")"
printf '\000\177\377' > expected.txt
if [ "$binary_code" != 200 ] || ! cmp -s body.txt expected.txt ||
    ! tr -d '\r' < headers.txt | grep -qi '^Content-Length: 3$' ||
    ! tr -d '\r' < headers.txt | grep -qi '^Content-Type: application/octet-stream$'; then
    echo "FAIL: binary bytes or headers differ" >&2
    cat headers.txt >&2
    exit 1
fi
echo "OK: GET /api/binary -> 200 (exact bytes)"
check GET /api/headers 200 cookies
if [ "$(tr -d '\r' < headers.txt | grep -ci '^Set-Cookie: [ab]=[12]$')" != 2 ] ||
    ! tr -d '\r' < headers.txt | grep -qi '^Set-Cookie: a=1$' ||
    ! tr -d '\r' < headers.txt | grep -qi '^Set-Cookie: b=2$'; then
    echo "FAIL: repeated Set-Cookie fields were lost or combined" >&2
    cat headers.txt >&2
    exit 1
fi
expect_length() {
    if [ "$(grep -ci '^Content-Length:' headers.txt)" != 1 ] ||
        ! tr -d '\r' < headers.txt | grep -qi "^Content-Length: $1$" ||
        grep -qi '^Transfer-Encoding:' headers.txt; then
        echo "FAIL: expected Content-Length $1 and no Transfer-Encoding" >&2
        cat headers.txt >&2
        exit 1
    fi
}

check GET /api/empty 200 ''
expect_length 0
check GET /api/empty-binary 200 ''
expect_length 0
check GET /api/framing 200 '日本語'
expect_length 9
check GET /api/no-content 204 ''
if grep -qiE '^(Content-Length|Transfer-Encoding):' headers.txt; then
    echo "FAIL: 204 must not advertise body framing" >&2
    cat headers.txt >&2
    exit 1
fi
check GET /api/reset-content 205 ''
expect_length 0
check GET /api/not-modified 304 ''

head_request() {
    head_code="$(curl -sS --noproxy '*' --connect-timeout 2 --max-time 5 \
        --head -D headers.txt -o /dev/null -w '%{http_code}' \
        "http://127.0.0.1:$PORT$1")"
    if [ "$head_code" != 200 ]; then
        echo "FAIL: HEAD $1 -> $head_code" >&2
        exit 1
    fi
}
head_length() {
    head_request "$1"
    expect_length "$2"
    echo "OK: HEAD $1 -> 200 (representation byte length $2)"
}
head_length /api/utf8 9
head_length /api/binary 3
head_length /api/empty-binary 0
head_length /api/framing 9
# An empty text body may be an unmaterialized HEAD representation.
# Without explicit length metadata the adapter deliberately omits framing.
head_request /api/empty
if grep -qiE '^(Content-Length|Transfer-Encoding):' headers.txt; then
    echo "FAIL: HEAD empty text with unspecified metadata must omit framing" >&2
    cat headers.txt >&2
    exit 1
fi
echo "OK: HEAD /api/empty -> 200 without length metadata"

# Exercise typed helpers through independently mounted public packages,
# including exact error response and URI decoding.
check GET /api/products 200 'limit=20; archived=false'
check GET '/api/products?limit=%32%35&archived=true' 200 'limit=25; archived=true'
check GET '/api/products?limit=oops' 400 "{\"error\":\"invalid query parameter 'limit': expected an integer\"}"
check GET '/api/products?limit=2147483648' 400 "{\"error\":\"invalid query parameter 'limit': expected an integer\"}"
check GET '/api/products?archived=yes' 400 "{\"error\":\"invalid query parameter 'archived': expected true or false\"}"

echo "=== mounted consumer: ALL OK ==="
