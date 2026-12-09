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
PORT="${PORT:-8080}"
WORK="/tmp/flix-web-integration"
BASE="http://localhost:$PORT"

if [ ! -f "$FLIX_JAR" ]; then
    mkdir -p "$(dirname "$FLIX_JAR")"
    echo "Downloading flix.jar 0.81.0 to $FLIX_JAR ..."
    curl -L -o "$FLIX_JAR" "https://github.com/flix/flix/releases/download/v0.81.0/flix.jar"
fi

echo "=== Assembling integration project in $WORK ==="
rm -rf "$WORK"
mkdir -p "$WORK/src/Web" "$WORK/test" "$WORK/scripts"
cp "$ROOT/packages/flix-web-core/src/Web.flix" "$WORK/src/"
cp "$ROOT/packages/flix-web-core/src/Web/"*.flix "$WORK/src/Web/"
cp "$ROOT/packages/flix-web-core/test/TestRouter.flix" "$WORK/test/"
cp "$ROOT/packages/flix-web-core/scripts/check-plain.sh" "$WORK/scripts/"
cp "$ROOT/packages/flix-web-jdk/src/Main.flix" "$WORK/src/"
cp "$ROOT/packages/flix-web-jdk/test/TestJdk.flix" "$WORK/test/"
cp -R "$ROOT/packages/flix-web-jdk/static" "$WORK/static"
# The jdk side reads the core through the core:: mount. In the integration
# project the core lives in the same project, so strip the mount prefix.
for f in "$WORK/src/Main.flix" "$WORK/test/TestJdk.flix"; do
    sed 's/core:://g' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
done
# The demo binds 8080 by default; allow another port when 8080 is taken locally.
sed "s/serve(8080/serve($PORT/" "$WORK/src/Main.flix" > "$WORK/src/Main.flix.port" && mv "$WORK/src/Main.flix.port" "$WORK/src/Main.flix"
cat > "$WORK/flix.toml" <<'EOF'
[package]
version = "0.5.0"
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
trap 'kill $SRV 2>/dev/null || true' EXIT
UP=0
i=0
while [ "$i" -lt 24 ]; do
    sleep 5
    i=$((i + 1))
    if curl -s $BASE/health >/dev/null 2>&1; then
        UP=1
        echo "Server up after $((i * 5))s"
        break
    fi
done
if [ "$UP" -ne 1 ]; then
    echo "Server did not come up. server.log:" >&2
    cat server.log >&2
    exit 1
fi

# method path expected-status body-substring [data]
check() {
    method="$1"; path="$2"; want="$3"; want_body="$4"; data="${5:-}"; ct="${6:-}"
    if [ -n "$ct" ]; then set -- -H "Content-Type: $ct"; else set --; fi
    if [ -n "$data" ]; then
        got="$(curl -s -o /tmp/flix-web-body.txt -w "%{http_code}" -X "$method" "$@" -d "$data" "$BASE$path")"
    else
        got="$(curl -s -o /tmp/flix-web-body.txt -w "%{http_code}" -X "$method" "$@" "$BASE$path")"
    fi
    body="$(cat /tmp/flix-web-body.txt)"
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
echo_code="$(curl -s -o /tmp/flix-web-json-body.txt -D /tmp/flix-web-json-headers.txt -w "%{http_code}" -X POST -H 'Content-Type: application/json' -d '{"name":"alice"}' $BASE/echo)"
echo_body="$(cat /tmp/flix-web-json-body.txt)"
echo_content_type="$(awk '/^[Cc]ontent-[Tt]ype:/ { sub(/^[^:]*:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit }' /tmp/flix-web-json-headers.txt)"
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
want_hdr POST /users/42 Allow "GET, PUT, DELETE"
want_hdr GET /users Allow "POST"
want_hdr GET / X-Content-Type-Options nosniff
want_hdr DELETE /users/7 X-Content-Type-Options nosniff
if hdr DELETE /users/7 | grep -qi '^content-type:'; then
    echo "FAIL: DELETE /users/7 (204) must not send Content-Type" >&2
    exit 1
fi
echo "OK: DELETE /users/7 (204) sends no Content-Type"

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
    code="$(curl --path-as-is -s -o /tmp/flix-web-body.txt -w "%{http_code}" "$BASE$evil")"
    if [ "$code" != "404" ]; then
        echo "FAIL: traversal $evil -> $code '$(cat /tmp/flix-web-body.txt)' (expected 404)" >&2
        exit 1
    fi
    echo "OK: traversal $evil -> 404"
done

# Binary files are served byte-for-byte, not through a UTF-8 round trip.
curl -s -o /tmp/flix-web-pixel.png "$BASE/static/img/pixel.png"
if cmp -s /tmp/flix-web-pixel.png "$WORK/static/img/pixel.png"; then
    echo "OK: GET /static/img/pixel.png bytes match static/img/pixel.png"
else
    echo "FAIL: GET /static/img/pixel.png bytes differ from static/img/pixel.png" >&2
    exit 1
fi

echo "=== content type check (415) ==="
check POST /users-json 415 "unsupported media type" '{"name":"alice","age":30}' text/plain
# curl -d without -H sends application/x-www-form-urlencoded, which must be rejected too.
check POST /users-json 415 "unsupported media type" '{"name":"alice","age":30}'

echo "=== body size limit (413) ==="
head -c 1100000 /dev/zero | tr '\0' 'a' > /tmp/flix-web-big.txt
big_code="$(curl -s -o /tmp/flix-web-body.txt -w "%{http_code}" -X POST -H 'Content-Type: application/json' --data-binary @/tmp/flix-web-big.txt $BASE/echo)"
if [ "$big_code" != "413" ] || ! grep -Fq 'payload too large' /tmp/flix-web-body.txt; then
    echo "FAIL: POST /echo with 1.1MB body -> $big_code '$(cat /tmp/flix-web-body.txt)' (expected 413)" >&2
    exit 1
fi
echo "OK: POST /echo with 1.1MB body -> 413 $(cat /tmp/flix-web-body.txt)"

kill $SRV 2>/dev/null || true
wait $SRV 2>/dev/null || true
trap - EXIT

for expected_log in "POST /users -> 201" "POST /echo -> 200" "POST /users-json -> 415" "POST /echo -> 413" "DELETE /users/7 -> 204" "PUT /users/7 -> 200" "GET / -> 200" "GET /static/index.html -> 200" "GET /static/missing.html -> 404"; do
    if grep -Fq "$expected_log" server.log; then
        echo "OK: server.log contains '$expected_log'"
    else
        echo "FAIL: server.log missing '$expected_log'. server.log:" >&2
        cat server.log >&2
        exit 1
    fi
done

echo "=== integration: ALL OK ==="
