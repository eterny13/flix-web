#!/bin/sh
# build-integration.sh — assembles core + jdk into a single temporary project
# and runs check / test / server startup + curl without a GitHub dependency.
# Flix has no local-path dependencies, so the jdk package alone cannot be
# checked before core is published. This script covers that gap.
# Usage: FLIX_JAR=/path/to/flix.jar bash scripts/build-integration.sh
# (if unspecified, uses /tmp/flix-web-ci/flix.jar and downloads it if missing)
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FLIX_JAR="${FLIX_JAR:-/tmp/flix-web-ci/flix.jar}"
# Allocate a loopback-only ephemeral port by default. PORT remains an
# optional explicit override for debugging, never a readiness assumption.
PORT="${PORT:-0}"
case "$PORT" in
    ''|*[!0-9]*) echo "PORT must be between 0 and 65535" >&2; exit 2 ;;
esac
if [ "${#PORT}" -gt 5 ] || [ "$PORT" -gt 65535 ]; then
    echo "PORT must be between 0 and 65535" >&2
    exit 2
fi
PORT="$(awk -v p="$PORT" 'BEGIN { printf "%.0f", p+0 }')"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/flix-web-integration.XXXXXX")"
SRV=""
stop_server() {
    if [ -n "$SRV" ]; then
        kill "$SRV" 2>/dev/null || true
        wait "$SRV" 2>/dev/null || true
        SRV=""
    fi
}
cleanup() {
    stop_server
    rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

FLIX_JAR="$(sh "$ROOT/scripts/resolve-flix-jar.sh" "$FLIX_JAR")"

# All following requests target the local fixture only. Never inherit an
# HTTP proxy or hang indefinitely on a server waiting for more bytes.
curl() {
    command curl --noproxy '*' --connect-timeout 2 --max-time 15 -S "$@"
}

echo "=== Assembling integration project in $WORK ==="
mkdir -p "$WORK/src/Web" "$WORK/test" "$WORK/scripts"
cp "$ROOT/packages/flix-web-core/src/Web.flix" "$WORK/src/"
cp "$ROOT/packages/flix-web-core/src/Web/"*.flix "$WORK/src/Web/"
cp "$ROOT/packages/flix-web-core/test/"*.flix "$WORK/test/"
cp "$ROOT/packages/flix-web-core/scripts/check-plain.sh" "$WORK/scripts/"
cp "$ROOT/packages/flix-web-jdk/src/Main.flix" "$WORK/src/"
cp "$ROOT/packages/flix-web-jdk/test/TestJdk.flix" "$WORK/test/"
cp -R "$ROOT/packages/flix-web-jdk/static" "$WORK/static"
# The jdk side reads the core through the core:: mount. In the integration
# project the core lives in the same project, so strip the mount prefix.
for f in "$WORK/src/Main.flix" "$WORK/test/TestJdk.flix"; do
    sed 's/core:://g' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
done
# Only the temporary demo source is rewritten. Do not accidentally start
# the normal all-interface server if the upstream demo changes shape.
grep -Fq 'serve(8080, appWith(loadStaticDir("static")))' "$WORK/src/Main.flix"
sed "s/serve(8080, appWith/serveOn(\"127.0.0.1\", $PORT, appWith/" "$WORK/src/Main.flix" > "$WORK/src/Main.flix.port"
mv "$WORK/src/Main.flix.port" "$WORK/src/Main.flix"
cat > "$WORK/flix.toml" <<'EOF'
[package]
version = "0.0.0"
flix = "0.81.0"
EOF

cd "$WORK"

echo "=== flix check ==="
java -jar "$FLIX_JAR" check
echo "=== flix test ==="
java -jar "$FLIX_JAR" test
echo "=== check-plain ==="
bash scripts/check-plain.sh

echo "=== server + curl ==="
java -jar "$FLIX_JAR" run > server.log 2>&1 &
SRV=$!
UP=0
i=0
while [ "$i" -lt 60 ]; do
    kill -0 "$SRV" 2>/dev/null || break
    bound_port="$(sed -nE 's/^Listening on port ([0-9]+) \(Ctrl-C to stop\)$/\1/p' server.log | head -n 1)"
    if [ -n "$bound_port" ]; then
        BASE="http://127.0.0.1:$bound_port"
        if { [ "$PORT" = 0 ] || [ "$PORT" = "$bound_port" ]; } &&
            curl -fs "$BASE/health" > ready.txt 2>/dev/null &&
            [ "$(cat ready.txt)" = '{"status":"ok"}' ]; then
            UP=1
            echo "Server ready on loopback port $bound_port"
            break
        fi
    fi
    i=$((i + 1))
    sleep 2
done
if [ "$UP" -ne 1 ] || ! kill -0 "$SRV" 2>/dev/null; then
    echo "Server did not come up. server.log:" >&2
    cat server.log >&2
    exit 1
fi

# method path expected-status body-substring [data]
check() {
    method="$1"; path="$2"; want="$3"; want_body="$4"; data="${5:-}"; ct="${6:-}"
    if [ -n "$ct" ]; then set -- -H "Content-Type: $ct"; else set --; fi
    if [ -n "$data" ]; then
        got="$(curl -s -o "$WORK/flix-web-body.txt" -w "%{http_code}" -X "$method" "$@" -d "$data" "$BASE$path")"
    else
        got="$(curl -s -o "$WORK/flix-web-body.txt" -w "%{http_code}" -X "$method" "$@" "$BASE$path")"
    fi
    body="$(cat "$WORK/flix-web-body.txt")"
    if [ "$got" != "$want" ]; then
        echo "FAIL: $method $path -> $got (expected $want)" >&2
        exit 1
    fi
    case "$body" in
        *"$want_body"*) echo "OK: $method $path -> $got $body" ;;
        *) echo "FAIL: $method $path body '$body' (expected to contain '$want_body')" >&2; exit 1 ;;
    esac
}

check GET / 200 "Hello, Flix!"
check GET /health 200 '{"status":"ok"}'
check GET /users/42 200 "User 42"
check GET /users 405 "Method Not Allowed"
check GET "/search?q=flix" 200 "Search: flix"
check GET "/search?q=hello%20world" 200 "Search: hello world"
check GET "/search?q=%E6%97%A5%E6%9C%AC%E8%AA%9E" 200 "Search: 日本語"
check GET /search 200 "Search: (empty)"
check GET /nope 404 "Not Found"
check GET /users/42/posts 404 "Not Found"
check POST / 405 "Method Not Allowed"
check POST /users 201 "Created: alice" "alice"
check POST /users 201 "Created: アリス" "アリス"

echo "=== JSON echo + response headers ==="
echo_code="$(curl -s -o "$WORK/flix-web-json-body.txt" -D "$WORK/flix-web-json-headers.txt" -w "%{http_code}" -X POST -H 'Content-Type: application/json' -d '{"name":"alice"}' $BASE/echo)"
echo_body="$(cat "$WORK/flix-web-json-body.txt")"
echo_content_type="$(awk '/^[Cc]ontent-[Tt]ype:/ { sub(/^[^:]*:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit }' "$WORK/flix-web-json-headers.txt")"
if [ "$echo_code" != "200" ] || [ "$echo_body" != '{"name":"alice"}' ]; then
    echo "FAIL: POST /echo -> $echo_code, Content-Type '$echo_content_type', body '$echo_body'" >&2
    exit 1
fi
case "$echo_content_type" in
    application/json*) echo "OK: POST /echo -> $echo_code Content-Type: $echo_content_type $echo_body" ;;
    *) echo "FAIL: POST /echo returned Content-Type '$echo_content_type'" >&2; exit 1 ;;
esac

check POST /echo 400 "Bad Request" "{invalid"

echo "=== typed JSON ==="
check POST /users-json 201 '{"age":30,"name":"alice"}' '{"name":"alice","age":30}' application/json
check POST /users-json 201 '{"age":30,"name":"alice"}' '{"name":"alice","age":30}' 'application/json; charset=utf-8'
check POST /users-json 400 "{\"error\":\"missing key 'age'\"}" '{"name":"alice"}' application/json
check POST /users-json 400 "error" '{bad' application/json

echo "=== JSON errors, PUT / DELETE, typed path params ==="
check GET /nope 404 '{"error":"Not Found"}'
check GET /users 405 '{"error":"Method Not Allowed"}'
check PUT /users/7 200 '{"age":30,"id":7,"name":"alice"}' '{"name":"alice","age":30}' application/json
check PUT /users/abc 400 "invalid path parameter" '{"name":"alice","age":30}' application/json
check PUT /users/7 415 "unsupported media type" '{}' text/plain
check DELETE /users/7 204 ""
check DELETE /users/abc 400 "invalid path parameter"

echo "=== response headers (Allow, middleware, 204) ==="
hdr() { curl -s -D - -o /dev/null -X "$1" "$BASE$2"; }
want_hdr() {
    out="$(hdr "$1" "$2")"
    if printf '%s' "$out" | grep -qi "^$3: $4"; then
        echo "OK: $1 $2 has header '$3: $4'"
    else
        echo "FAIL: $1 $2 lacks header '$3: $4'. Got:" >&2
        printf '%s\n' "$out" >&2
        exit 1
    fi
}
want_hdr POST /users/42 Allow "GET, HEAD, PUT, DELETE"
want_hdr GET /users Allow "POST"
want_hdr GET / X-Content-Type-Options nosniff
want_hdr DELETE /users/7 X-Content-Type-Options nosniff
if hdr DELETE /users/7 | grep -qi '^content-type:'; then
    echo "FAIL: DELETE /users/7 (204) must not send Content-Type" >&2
    exit 1
fi
echo "OK: DELETE /users/7 (204) sends no Content-Type"

echo "=== redirects, cookies, forms, HEAD ==="
check GET /redirect 302 ""
want_hdr GET /redirect Location "/"
check GET /set-cookie 200 "Cookie set"
want_hdr GET /set-cookie Set-Cookie "session=demo; Path=/; SameSite=Lax; HttpOnly"
check GET /cookie 200 "Cookie: (none)"
cookie_body="$(curl -s -H 'Cookie: session=abc; theme=dark' "$BASE/cookie")"
if [ "$cookie_body" != "Cookie: abc" ]; then
    echo "FAIL: GET /cookie with Cookie header -> '$cookie_body'" >&2
    exit 1
fi
echo "OK: GET /cookie with Cookie header -> $cookie_body"
check POST /form 200 '"name":"alice smith"' "name=alice+smith&role=admin"
check POST /form 415 "unsupported media type" "name=x" text/plain

head_code="$(curl -s -o /dev/null -w "%{http_code}" --head "$BASE/")"
head_type="$(curl -s --head "$BASE/" | awk '/^[Cc]ontent-[Tt]ype:/ { sub(/^[^:]*:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit }')"
if [ "$head_code" != "200" ]; then
    echo "FAIL: HEAD / -> $head_code (expected 200)" >&2
    exit 1
fi
case "$head_type" in
    text/plain*) echo "OK: HEAD / -> $head_code Content-Type: $head_type" ;;
    *) echo "FAIL: HEAD / returned Content-Type '$head_type'" >&2; exit 1 ;;
esac

echo "=== static files (GET /static/*) ==="
check GET /static/index.html 200 "flix-web static demo"
check GET /static/hello.txt 200 "Hello from static/hello.txt"
check GET /static/docs/notes.txt 200 "Nested static file"
check GET /static/missing.html 404 '{"error":"Not Found"}'
check GET /static 404 '{"error":"Not Found"}'
want_hdr GET /static/index.html Content-Type "text/html; charset=utf-8"
want_hdr GET /static/style.css Content-Type "text/css; charset=utf-8"
want_hdr GET /static/app.js Content-Type "text/javascript; charset=utf-8"
want_hdr GET /static/hello.txt Content-Type "text/plain; charset=utf-8"
want_hdr GET /static/img/pixel.png Content-Type "image/png"
want_hdr GET /static/missing.html X-Content-Type-Options nosniff

# Traversal attempts must never read files outside static/ (curl would
# normally normalize "/../", so send the path as-is).
for evil in "/static/../flix.toml" "/static/..%2fflix.toml" "/static/%2e%2e/flix.toml" "/static/%2e%2e%2fflix.toml" "/static/docs/../../flix.toml"; do
    code="$(curl --path-as-is -s -o "$WORK/flix-web-body.txt" -w "%{http_code}" "$BASE$evil")"
    if [ "$code" != "404" ]; then
        echo "FAIL: traversal $evil -> $code '$(cat "$WORK/flix-web-body.txt")' (expected 404)" >&2
        exit 1
    fi
    echo "OK: traversal $evil -> 404"
done

# Binary files are served byte-for-byte, not through a UTF-8 round trip.
curl -s -o "$WORK/flix-web-pixel.png" "$BASE/static/img/pixel.png"
if cmp -s "$WORK/flix-web-pixel.png" "$WORK/static/img/pixel.png"; then
    echo "OK: GET /static/img/pixel.png bytes match static/img/pixel.png"
else
    echo "FAIL: GET /static/img/pixel.png bytes differ from static/img/pixel.png" >&2
    exit 1
fi

echo "=== static ETag, conditional GET, ranges ==="
want_hdr GET /static/hello.txt Accept-Ranges bytes
curl -s -D "$WORK/flix-web-static-headers.txt" -o /dev/null "$BASE/static/hello.txt"
etag="$(awk '/^[Ee][Tt]ag:/ { sub(/^[^:]*:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit }' "$WORK/flix-web-static-headers.txt")"
case "$etag" in
    \"*\") echo "OK: GET /static/hello.txt ETag: $etag" ;;
    *) echo "FAIL: GET /static/hello.txt ETag '$etag'" >&2; exit 1 ;;
esac
rm -f "$WORK/flix-web-304-body.txt"
code304="$(curl -s -o "$WORK/flix-web-304-body.txt" -w "%{http_code}" -H "If-None-Match: $etag" "$BASE/static/hello.txt")"
if [ "$code304" != "304" ] || [ -s "$WORK/flix-web-304-body.txt" ]; then
    echo "FAIL: conditional GET /static/hello.txt -> $code304 body '$(cat "$WORK/flix-web-304-body.txt" 2>/dev/null || true)' (expected 304 with empty body)" >&2
    exit 1
fi
echo "OK: conditional GET /static/hello.txt -> 304"

hello_len="$(wc -c < "$WORK/static/hello.txt" | tr -d ' ')"
range_code="$(curl -s -D "$WORK/flix-web-range-headers.txt" -o "$WORK/flix-web-range-body.txt" -w "%{http_code}" -H 'Range: bytes=0-4' "$BASE/static/hello.txt")"
range_body="$(cat "$WORK/flix-web-range-body.txt")"
range_cr="$(awk '/^[Cc]ontent-[Rr]ange:/ { sub(/^[^:]*:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit }' "$WORK/flix-web-range-headers.txt")"
if [ "$range_code" != "206" ] || [ "$range_body" != "Hello" ] || [ "$range_cr" != "bytes 0-4/$hello_len" ]; then
    echo "FAIL: range GET /static/hello.txt -> $range_code body '$range_body' Content-Range '$range_cr' (expected 206 Hello bytes 0-4/$hello_len)" >&2
    exit 1
fi
echo "OK: range GET /static/hello.txt -> 206 $range_body ($range_cr)"
unsat_code="$(curl -s -D "$WORK/flix-web-range-headers.txt" -o "$WORK/flix-web-body.txt" -w "%{http_code}" -H 'Range: bytes=999-' "$BASE/static/hello.txt")"
unsat_cr="$(awk '/^[Cc]ontent-[Rr]ange:/ { sub(/^[^:]*:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit }' "$WORK/flix-web-range-headers.txt")"
if [ "$unsat_code" != "416" ] || [ "$unsat_cr" != "bytes */$hello_len" ] || ! grep -Fq 'range not satisfiable' "$WORK/flix-web-body.txt"; then
    echo "FAIL: unsatisfiable range GET /static/hello.txt -> $unsat_code Content-Range '$unsat_cr' body '$(cat "$WORK/flix-web-body.txt")'" >&2
    exit 1
fi
echo "OK: unsatisfiable range GET /static/hello.txt -> 416"

echo "=== If-Range prevents stale partial downloads ==="
ifrange_headers="$WORK/if-range-headers.txt"
ifrange_body="$WORK/if-range-body.txt"
code="$(curl -s -D "$ifrange_headers" -o "$ifrange_body" -w "%{http_code}" \
    -H 'Range: bytes=0-4' -H "If-Range: $etag" "$BASE/static/hello.txt")"
if [ "$code" != 206 ] || [ "$(cat "$ifrange_body")" != Hello ] ||
    ! tr -d '\r' < "$ifrange_headers" | grep -qi "^Content-Range: bytes 0-4/$hello_len$"; then
    echo "FAIL: valid strong If-Range did not return matching partial bytes" >&2
    cat "$ifrange_headers" >&2
    exit 1
fi
echo "OK: matching strong If-Range -> 206"

check_stale_if_range() {
    code="$(curl -s -D "$ifrange_headers" -o "$ifrange_body" -w "%{http_code}" \
        -H 'Range: bytes=0-4' "$@" "$BASE/static/hello.txt")"
    if [ "$code" != 200 ] || ! cmp -s "$ifrange_body" "$WORK/static/hello.txt" ||
        grep -qi '^Content-Range:' "$ifrange_headers"; then
        echo "FAIL: invalid If-Range must return the complete representation" >&2
        cat "$ifrange_headers" >&2
        exit 1
    fi
    echo "OK: $* -> complete 200"
}
check_stale_if_range -H 'If-Range: "previous-tag"'
check_stale_if_range -H "If-Range: W/$etag"
check_stale_if_range -H "If-Range: $etag" -H "If-Range: $etag"
check_stale_if_range -H 'If-Range: Wed, 21 Oct 2015 07:28:00 GMT'
rm -f "$ifrange_body"
code="$(curl -s -D "$ifrange_headers" -o "$ifrange_body" -w "%{http_code}" \
    -H 'Range: bytes=0-4' -H 'If-Range: "previous-tag"' \
    -H "If-None-Match: $etag" "$BASE/static/hello.txt")"
if [ "$code" != 304 ] || [ -s "$ifrange_body" ]; then
    echo "FAIL: If-None-Match must take precedence over If-Range" >&2
    exit 1
fi
echo "OK: matching If-None-Match with stale If-Range -> 304"

echo "=== HEAD ignores Range ==="
for range in "bytes=0-4" "bytes=999-"; do
    code="$(curl -sS --head -D "$WORK/head-range-headers.txt" -o /dev/null -w "%{http_code}" -H "Range: $range" "$BASE/static/hello.txt")"
    if [ "$code" != "200" ] || grep -qi '^Content-Range:' "$WORK/head-range-headers.txt"; then
        echo "FAIL: HEAD with Range $range -> $code" >&2
        cat "$WORK/head-range-headers.txt" >&2
        exit 1
    fi
    echo "OK: HEAD with Range $range -> 200 without Content-Range"
done

echo "=== content type check (415) ==="
check POST /users-json 415 "unsupported media type" '{"name":"alice","age":30}' text/plain
# curl -d without -H sends application/x-www-form-urlencoded, which must be rejected too.
check POST /users-json 415 "unsupported media type" '{"name":"alice","age":30}'

echo "=== body size limit (413) ==="
head -c 1100000 /dev/zero | tr '\0' 'a' > "$WORK/flix-web-big.txt"
big_code="$(curl -s -o "$WORK/flix-web-body.txt" -w "%{http_code}" -X POST -H 'Content-Type: application/json' --data-binary @"$WORK/flix-web-big.txt" $BASE/echo)"
if [ "$big_code" != "413" ] || ! grep -Fq 'payload too large' "$WORK/flix-web-body.txt"; then
    echo "FAIL: POST /echo with 1.1MB body -> $big_code '$(cat "$WORK/flix-web-body.txt")' (expected 413)" >&2
    exit 1
fi
echo "OK: POST /echo with 1.1MB body -> 413 $(cat "$WORK/flix-web-body.txt")"

stop_server

for expected_log in "POST /users -> 201" "POST /echo -> 200" "POST /users-json -> 415" "POST /echo -> 413" "DELETE /users/7 -> 204" "PUT /users/7 -> 200" "GET / -> 200" "HEAD / -> 200" "GET /redirect -> 302" "POST /form -> 200" "GET /set-cookie -> 200" "GET /static/index.html -> 200" "GET /static/hello.txt -> 200" "GET /static/hello.txt -> 206" "GET /static/hello.txt -> 304" "GET /static/hello.txt -> 416" "GET /static/missing.html -> 404"; do
    if grep -Fq "$expected_log" server.log; then
        echo "OK: server.log contains '$expected_log'"
    else
        echo "FAIL: server.log missing '$expected_log'. server.log:" >&2
        cat server.log >&2
        exit 1
    fi
done

echo "=== integration: ALL OK ==="
