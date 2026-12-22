#!/bin/sh
# Offline behavior tests: synthetic manifests and a fake read-only git lookup.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/flix-release-preflight-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/bin" "$WORK/repo/scripts" \
    "$WORK/repo/packages/flix-web-core" "$WORK/repo/packages/flix-web-jdk"
cp "$ROOT/scripts/release-preflight.sh" "$WORK/repo/scripts/"
printf '[package]\nversion = "0.8.0"\n' > "$WORK/repo/packages/flix-web-core/flix.toml"
printf '[package]\nversion = "0.6.1"\n' > "$WORK/repo/packages/flix-web-jdk/flix.toml"

cat > "$WORK/bin/git" <<'GIT'
#!/bin/sh
printf '%s\n' "$@" > "$FAKE_GIT_LOG"
exit "$FAKE_GIT_STATUS"
GIT
chmod +x "$WORK/bin/git"

run_preflight() {
    git_status="$1"; shift
    : > "$WORK/output"
    : > "$WORK/git.log"
    PATH="$WORK/bin:$PATH" FAKE_GIT_STATUS="$git_status" FAKE_GIT_LOG="$WORK/git.log" \
        GITHUB_OUTPUT="$WORK/output" sh "$WORK/repo/scripts/release-preflight.sh" "$@" \
        > "$WORK/stdout" 2> "$WORK/stderr"
}

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

expect_success() {
    package="$1"; version="$2"
    run_preflight 2 "$package" "$version" refs/heads/main || {
        cat "$WORK/stderr" >&2
        fail "valid $package release rejected"
    }
    printf 'dir=packages/flix-web-%s\nrepo=eterny13/flix-web-%s\ntag=v%s\nversion=%s\n' \
        "$package" "$package" "$version" "$version" > "$WORK/expected"
    cmp "$WORK/expected" "$WORK/output"
    printf '%s\n' ls-remote --exit-code --tags \
        "https://github.com/eterny13/flix-web-$package.git" "refs/tags/v$version" > "$WORK/expected"
    cmp "$WORK/expected" "$WORK/git.log"
    printf 'OK: valid %s release with absent tag\n' "$package"
}

expect_failure() {
    message="$1"; lookup="$2"; shift 2
    if run_preflight "$@"; then
        fail "accepted invalid release: $message"
    fi
    [ ! -s "$WORK/output" ] || fail "invalid release emitted outputs"
    if [ "$lookup" = no ]; then
        [ ! -s "$WORK/git.log" ] || fail "invalid request reached remote lookup"
    else
        [ -s "$WORK/git.log" ] || fail "missing remote lookup"
    fi
    grep -Fq "$message" "$WORK/stderr" || {
        cat "$WORK/stderr" >&2
        fail "unexpected error for $message"
    }
    printf 'OK: %s\n' "$message"
}

expect_success core 0.8.0
expect_success jdk 0.6.1
expect_failure "must be dispatched from main" no 2 core 0.8.0 refs/heads/feature
expect_failure "unknown release package" no 2 other 0.8.0 refs/heads/main
expect_failure "version must look like" no 2 core 0.8 refs/heads/main
expect_failure "version must look like" no 2 core "$(printf '0.8.0\n0.8.0')" refs/heads/main
expect_failure "bump the version" no 2 core 0.8.1 refs/heads/main
expect_failure "already exists" yes 0 core 0.8.0 refs/heads/main
expect_failure "unable to verify" yes 128 core 0.8.0 refs/heads/main
echo "release preflight: OK"
