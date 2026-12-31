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
mkdir assets
printf 'asset-data' > assets/hello.txt
printf 'SECRET=1' > assets/.env
cat > src/Main.flix <<'FLIX'
use core::Web.Route.{Route, get, post, group}
use core::Web.Response.{ok, mk, binary, addHeader, withHeader, clearCookie, html, conflictJson}
use core::Web.Request.{queryParam, body, optionalInt32QueryParam, optionalBoolQueryParam, requireInt64QueryParam, formDecodeStrict, formDecodeAllStrict, requireFormField, optionalInt32FormField, optionalBoolFormField}
use core::Web.Request.{parseQueryUnique, formDecodeUniqueStrict}
use core::Web.Cors.{apply => corsApply, defaultConfig, withAllowOrigins, withAllowHeaders, withAllowCredentials}
use core::Web.Middleware.{requireJson, requireForm, wrapRouter, withDefaultResponseHeader}
use core::Web.StaticFile.{StaticFiles, fileHandler}
use jdk::loadStaticDir
use jdk::serve
use jdk::serveOn
use jdk::serveOnWithLimit
use jdk::serveWithLimit
use jdk::serveHandlerOnWithLimit
use jdk::serveHandlerOnWithQueryParser
use jdk::startHandlerOnWithQueryParser
use jdk::start
use jdk::startOn
use jdk::startWithLimit
use jdk::startOnWithLimit
use jdk::startHandlerOnWithLimit
use jdk::serverPort
use jdk::stopServer
use jdk::Server

def routes(files: StaticFiles): List[Route] =
    List.append(group("/api",
        get("/health", _ -> ok("mounted-consumer-ready")) ::
        get("/query", req -> ok(
            Option.getWithDefault("", queryParam("q", req)) + "/" +
            Option.getWithDefault("", queryParam("lang", req)))) ::
        get("/id64", req -> match requireInt64QueryParam("id", req) {
            case Err(r) => r
            case Ok(n) => ok("${n}")
        }) ::
        get("/page", _ -> html("<h1>ok</h1>")) ::
        get("/conflict", _ -> conflictJson("exists")) ::
        get("/crash", req -> ok("${String.charAt(0, body(req))}")) ::
        get("/utf8", _ -> ok("日本語")) ::
        post("/echo", req -> ok(body(req))) ::
        post("/strict-json", requireJson()(req -> ok(body(req)))) ::
        post("/tags", requireForm()(req -> match formDecodeAllStrict(req) {
            case Err(r) => r
            case Ok(m) => ok(List.join(",", Option.getWithDefault(Nil, Map.get("tag", m))))
        })) ::
        post("/unique-form", req -> match formDecodeUniqueStrict(req) {
            case Err(r) => r
            case Ok(form) => ok(Option.getWithDefault("", Map.get("name", form)))
        }) ::
        post("/form", req -> match formDecodeStrict(req) {
            case Err(r) => r
            case Ok(form) => match requireFormField("name", form) {
                case Err(r) => r
                case Ok(name) => match optionalInt32FormField("count", form) {
                    case Err(r) => r
                    case Ok(count) => match optionalBoolFormField("agree", form) {
                        case Err(r) => r
                        case Ok(agree) => ok("${name}/${Option.getWithDefault(1, count)}/${Option.getWithDefault(false, agree)}")
                    }
                }
            }
        }) ::
        get("/logout", _ -> clearCookie("session", ok("logged-out"))) ::
        get("/bad-header", _ -> withHeader("X-Bad", "ok\r\n X-Evil: 1", ok("nope"))) ::
        get("/assets/*", fileHandler(files)) ::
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
        get("/not-modified", _ -> mk(304, "text/plain", "must-not-leak")) :: Nil),
        List.append(
            corsApply(withAllowHeaders("Content-Type" :: Nil, withAllowOrigins("https://allowed.example" :: Nil, defaultConfig())),
                get("/api/cors", _ ->
                    addHeader("vArY", "Accept-Language, origin",
                        addHeader("Vary", "Accept-Encoding", ok("cors")))) ::
                get("/api/cors/bare", _ -> ok("bare")) ::
                get("/api/cors/star", _ -> addHeader("Vary", "*", ok("star"))) ::
                get("/api/cors/not-modified", _ ->
                    addHeader("Vary", "Accept-Encoding", mk(304, "text/plain", ""))) :: Nil),
            corsApply(withAllowCredentials(true, defaultConfig()),
                get("/api/cors/creds", _ -> ok("creds")) :: Nil)))

// Compile against all documented server entry points. Only the loopback/
// ephemeral configurable-limit Handler variant is run to avoid port conflicts.
pub def serveWithDefaults(): Unit \ IO = serve(8080, routes(Map.empty()))
pub def serveOnWithDefaults(): Unit \ IO = serveOn("127.0.0.1", 8080, routes(Map.empty()))
pub def serveWithConfiguredLimit(): Unit \ IO = serveWithLimit(8080, 64, routes(Map.empty()))
pub def serveOnWithConfiguredLimit(): Unit \ IO = serveOnWithLimit("127.0.0.1", 8080, 64, routes(Map.empty()))
pub def startDefaults(): Server \ IO = start(8080, routes(Map.empty()))
pub def startOnDefaults(): Server \ IO = startOn("127.0.0.1", 8080, routes(Map.empty()))
pub def startWithConfiguredLimit(): Server \ IO = startWithLimit(8080, 64, routes(Map.empty()))
pub def startOnWithConfiguredLimit(): Server \ IO = startOnWithLimit("127.0.0.1", 8080, 64, routes(Map.empty()))
pub def startHandlerLifecycle(): Unit \ IO =
    let s = startHandlerOnWithLimit("127.0.0.1", 0, 64, wrapRouter(withDefaultResponseHeader("X-Global", "1"), routes(Map.empty())));
    let _ = serverPort(s);
    stopServer(s, 0)

pub def serveHandlerWithConfiguredLimit(): Unit \ IO =
    serveHandlerOnWithLimit("127.0.0.1", 0, 64, wrapRouter(requireJson(), routes(Map.empty())))
pub def startWithUniqueQuery(): Server \ IO =
    startHandlerOnWithQueryParser("127.0.0.1", 0, 64, parseQueryUnique, wrapRouter(requireJson(), routes(Map.empty())))

def main(): Unit \ IO =
    serveHandlerOnWithQueryParser("127.0.0.1", 0, 64, parseQueryUnique,
        wrapRouter(withDefaultResponseHeader("X-Global", "1"), routes(loadStaticDir("assets"))))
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
    path="$1"; shift
    head_code="$(curl -sS --noproxy '*' --connect-timeout 2 --max-time 5 \
        --head -D headers.txt -o /dev/null -w '%{http_code}' \
        "$@" "http://127.0.0.1:$PORT$path")"
    if [ "$head_code" != 200 ]; then
        echo "FAIL: HEAD $path -> $head_code" >&2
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

# Vary names are case-insensitive list members; check their exact set and
# absence of duplicates without depending on field-line or member ordering.
expect_vary() {
    actual="$(awk 'tolower($0) ~ /^vary:/ {
        sub(/^[^:]*:[[:space:]]*/, ""); sub(/\r$/, "")
        n=split($0,a,",")
        for(i=1;i<=n;i++) {
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", a[i])
            if (a[i] != "") print tolower(a[i])
        }
    }' headers.txt | LC_ALL=C sort)"
    expected="$(printf '%s\n' "$@" | LC_ALL=C sort)"
    if [ "$actual" != "$expected" ]; then
        echo "FAIL: expected Vary fields '$expected'; actual '$actual'" >&2
        cat headers.txt >&2
        exit 1
    fi
}
expect_allowed_origin() {
    if ! tr -d '\r' < headers.txt | grep -qi '^Access-Control-Allow-Origin: https://allowed[.]example$'; then
        echo "FAIL: missing configured allow-origin response" >&2
        cat headers.txt >&2
        exit 1
    fi
}
expect_no_allowed_origin() {
    if grep -qi '^Access-Control-Allow-Origin:' headers.txt; then
        echo "FAIL: unexpectedly emitted allow-origin response" >&2
        cat headers.txt >&2
        exit 1
    fi
}
check GET /api/cors 200 cors -H 'Origin: https://allowed.example'
expect_allowed_origin
expect_vary accept-encoding accept-language origin
check GET /api/cors/bare 200 bare
expect_no_allowed_origin
expect_vary origin
check GET /api/cors/bare 200 bare -H 'Origin: https://denied.example'
expect_no_allowed_origin
expect_vary origin
check GET /api/cors/star 200 star -H 'Origin: https://allowed.example'
expect_allowed_origin
expect_vary '*'
head_request /api/cors/bare -H 'Origin: https://denied.example'
expect_no_allowed_origin
expect_vary origin
echo "OK: HEAD /api/cors/bare -> 200 with Vary"
check GET /api/cors/not-modified 304 ''
expect_no_allowed_origin
expect_vary accept-encoding origin
check OPTIONS /api/cors/bare 204 ''
expect_no_allowed_origin
expect_vary origin access-control-request-method access-control-request-headers
check OPTIONS /api/cors/bare 204 '' -H 'Origin: https://allowed.example' \
    -H 'Access-Control-Request-Method: GET' -H 'Access-Control-Request-Headers: content-type'
expect_allowed_origin
expect_vary origin access-control-request-method access-control-request-headers
check OPTIONS /api/cors/bare 403 '{"error":"CORS origin not allowed"}' \
    -H 'Origin: https://denied.example' -H 'Access-Control-Request-Method: GET'
expect_no_allowed_origin
expect_vary origin access-control-request-method access-control-request-headers
expect_no_vary() {
    if grep -qi '^Vary:' headers.txt; then
        echo "FAIL: router-generated errors unexpectedly gained Vary" >&2
        cat headers.txt >&2
        exit 1
    fi
}
check GET /api/cors/missing 404 '{"error":"Not Found"}' -H 'Origin: https://allowed.example'
expect_no_vary
check DELETE /api/cors/bare 405 '{"error":"Method Not Allowed"}' -H 'Origin: https://allowed.example'
expect_no_vary

# Exercise the strict media-type decision at the actual Java HTTP boundary.
# A valid vendor JSON type (including quoted separators) must still route;
# malformed types and singleton ambiguity must fail before the route.
json='{"name":"alice"}'
unsupported='{"error":"unsupported media type: expected application/json"}'
check POST /api/strict-json 200 "$json" --data-binary "$json" \
    -H 'Content-Type: Application/Vnd.Acme+Json; profile="a;b,c"'
check POST /api/strict-json 200 "$json" --data-binary "$json" \
    -H 'Content-Type: application/json;'
check POST /api/strict-json 415 "$unsupported" --data-binary "$json" \
    -H 'Content-Type: nonsense+json'
check POST /api/strict-json 415 "$unsupported" --data-binary "$json" \
    -H 'Content-Type: application/json, text/plain'
check POST /api/strict-json 415 "$unsupported" --data-binary "$json" \
    -H 'Content-Type: application/json' -H 'Content-Type: text/plain'
check POST /api/strict-json 415 "$unsupported" --data-binary "$json" \
    -H 'Content-Type: application/json' -H 'Content-Type: application/json'
check POST /api/strict-json 415 "$unsupported" --data-binary "$json" \
    -H 'Content-Type: application/json; broken'

# The externally mounted configurable-limit API counts UTF-8 wire bytes,
# accepts empty/at-limit bodies, rejects over-limit bodies without routing,
# and leaves the server available to a subsequent HTTP request.
at_limit="$(printf '%061d' 0)日"
over_limit="$(printf '%062d' 0)日"
check POST /api/echo 200 '' --data-binary ''
check POST /api/echo 200 "$at_limit" --data-binary "$at_limit"
check POST /api/echo 413 '{"error":"payload too large"}' --data-binary "$over_limit"
if ! tr -d '\r' < headers.txt | grep -qi '^Connection: close$'; then
    echo "FAIL: over-limit request must not leave this connection reusable" >&2
    cat headers.txt >&2
    exit 1
fi

# Exercise 0.10.0 / 0.9.0 features across the mounted package boundary.
check GET /api/assets/hello.txt 200 'asset-data'
check GET /api/assets/hello.txt 200 'asset-data' -H 'If-None-Match: garbage, "nope"'
check GET /api/assets/hello.txt 206 'asset-data' -H 'Range: bytes=0-9999999999'
check GET /api/assets/hello.txt 416 '{"error":"range not satisfiable"}' -H 'Range: bytes=9999999999-'
check GET /api/assets/.env 200 'SECRET=1'
if ! tr -d '\r' < headers.txt | grep -qi '^Content-Type: application/octet-stream$'; then
    echo "FAIL: dotfile .env should use application/octet-stream" >&2
    cat headers.txt >&2
    exit 1
fi

check POST /api/form 200 'alice/3/true' \
    -H 'Content-Type: application/x-www-form-urlencoded' \
    --data-binary '&name=alice&&count=3&agree=true&'
check POST /api/form 400 "{\"error\":\"invalid form field 'count': expected an integer\"}" \
    -H 'Content-Type: application/x-www-form-urlencoded' \
    --data-binary 'name=alice&count=bad'
check POST /api/form 415 '{"error":"unsupported media type: expected application/x-www-form-urlencoded"}' \
    -H 'Content-Type: text/plain' \
    --data-binary 'name=alice'
check GET /api/logout 200 'logged-out'
if ! tr -d '\r' < headers.txt | grep -qi '^Set-Cookie: session=; Path=/; Max-Age=0; SameSite=Lax; HttpOnly$'; then
    echo "FAIL: clearCookie did not emit Max-Age=0 Set-Cookie" >&2
    cat headers.txt >&2
    exit 1
fi

# CORS multi-line header and duplicate Origin hardening over live HTTP.
check OPTIONS /api/cors/bare 403 '{"error":"CORS preflight rejected"}' \
    -H 'Origin: https://allowed.example' \
    -H 'Access-Control-Request-Method: GET' \
    -H 'Access-Control-Request-Headers: content-type' \
    -H 'Access-Control-Request-Headers: x-denied'
check OPTIONS /api/cors/bare 403 '{"error":"CORS origin not allowed"}' \
    -H 'Origin: https://allowed.example' \
    -H 'Origin: https://denied.example' \
    -H 'Access-Control-Request-Method: GET'
check GET /api/cors/bare 200 bare \
    -H 'Origin: https://allowed.example' \
    -H 'Origin: https://denied.example'
expect_no_allowed_origin
expect_vary origin

# Fail-closed 500 on obs-fold header and 501 on unrecognized HTTP method.
check GET /api/bad-header 500 '{"error":"Internal Server Error"}'
if ! tr -d '\r' < headers.txt | grep -qi '^Connection: close$' || grep -qi '^X-Evil:' headers.txt; then
    echo "FAIL: bad response header must return 500 with Connection: close and no leak" >&2
    cat headers.txt >&2
    exit 1
fi
check TRACE /api/health 501 '{"error":"Not Implemented"}'
if ! tr -d '\r' < headers.txt | grep -qi '^Connection: close$'; then
    echo "FAIL: unrecognized method must return 501 with Connection: close" >&2
    cat headers.txt >&2
    exit 1
fi

# Exercise 0.11.0 / 0.10.0 features across the mounted package boundary.
expect_global() {
    if ! tr -d '\r' < headers.txt | grep -qi '^X-Global: 1$'; then
        echo "FAIL: missing global wrapRouter header X-Global: 1" >&2
        cat headers.txt >&2
        exit 1
    fi
}
check GET /api/health 200 mounted-consumer-ready
expect_global
check GET /no-such-route 404 '{"error":"Not Found"}'
expect_global
check POST /api/health 405 '{"error":"Method Not Allowed"}'
expect_global

check GET '/api/id64?id=9007199254740993' 200 '9007199254740993'
check GET '/api/id64?id=abc' 400 "{\"error\":\"invalid query parameter 'id': expected an integer\"}"
check POST /api/tags 200 'flix,web' \
    -H 'Content-Type: application/x-www-form-urlencoded' \
    --data-binary 'tag=flix&tag=web'
check POST /api/tags 415 '{"error":"unsupported media type: expected application/x-www-form-urlencoded"}' \
    -H 'Content-Type: text/plain' \
    --data-binary 'tag=flix'
check GET /api/page 200 '<h1>ok</h1>'
if ! tr -d '\r' < headers.txt | grep -qi '^Content-Type: text/html; charset=utf-8$'; then
    echo "FAIL: html response missing text/html content type" >&2
    cat headers.txt >&2
    exit 1
fi
check GET /api/conflict 409 '{"error":"exists"}'
check GET /api/cors/creds 200 creds -H 'Origin: null'
expect_no_allowed_origin
expect_vary origin
check OPTIONS /api/cors/creds 403 '{"error":"CORS origin not allowed"}' \
    -H 'Origin: null' -H 'Access-Control-Request-Method: GET'
check GET /api/crash 500 '{"error":"Internal Server Error"}'
if ! tr -d '\r' < headers.txt | grep -qi '^Connection: close$'; then
    echo "FAIL: unhandled exception must return 500 with Connection: close" >&2
    cat headers.txt >&2
    exit 1
fi

check GET /api/health 200 mounted-consumer-ready

# Core 0.12.0 / JDK 0.11.0. A query rejection precedes the wrapped
# router. Form errors come from the route itself.
check GET '/api/products?limit=1&%6Cimit=2' 400 '{"error":"duplicate query parameter"}'
if grep -qi '^X-Global:' headers.txt; then
    echo "FAIL: rejected query reached the wrapped handler" >&2
    exit 1
fi
check GET '/api/query?q=one+two&lang=%2B' 200 'one+two/+'
expect_global
check POST /api/unique-form 400 '{"error":"duplicate form field"}' --data-binary 'name=A&n%61me=B'
expect_global
check POST /api/unique-form 200 'Jane Doe' --data-binary 'name=Jane+Doe'
check POST /api/unique-form 415 '{"error":"unsupported media type: expected application/x-www-form-urlencoded"}' \
    -H 'Content-Type: text/plain' --data-binary 'name=A&name=B'

echo "=== mounted consumer: ALL OK ==="
