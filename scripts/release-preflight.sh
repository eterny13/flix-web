#!/bin/sh
# Resolve and validate a release before any writes to the package repository.
# Usage: GITHUB_OUTPUT=/path/to/output sh scripts/release-preflight.sh PACKAGE VERSION REF
set -eu

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

[ "$#" -eq 3 ] || fail "usage: release-preflight.sh PACKAGE VERSION REF"
: "${GITHUB_OUTPUT:?release-preflight requires GITHUB_OUTPUT}"

PACKAGE="$1"
VERSION="$2"
REF="$3"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

[ "$REF" = "refs/heads/main" ] || fail "release must be dispatched from main"

case "$PACKAGE" in
    core|jdk) ;;
    *) fail "unknown release package: $PACKAGE" ;;
esac

# Reject every non-version character before grep, including newlines.
case "$VERSION" in
    ''|*[!0123456789.]*) fail "version must look like 0.5.0" ;;
esac
printf '%s\n' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' ||
    fail "version must look like 0.5.0"

DIR="packages/flix-web-$PACKAGE"
REPO="eterny13/flix-web-$PACKAGE"
TAG="v$VERSION"
DECLARED="$(sed -nE 's/^version[[:space:]]*=[[:space:]]*"([^"]+)"[[:space:]]*$/\1/p' "$ROOT/$DIR/flix.toml")"
[ "$DECLARED" = "$VERSION" ] ||
    fail "$DIR/flix.toml declares $DECLARED but input is $VERSION; bump the version in a PR first"

# git ls-remote --exit-code distinguishes no matching ref (2) from transport
# errors. Do not interpret a failed network/authentication check as "no tag".
if git ls-remote --exit-code --tags "https://github.com/$REPO.git" "refs/tags/$TAG" >/dev/null; then
    fail "$REPO tag $TAG already exists; do not overwrite or retag a release"
else
    result=$?
    [ "$result" -eq 2 ] || fail "unable to verify $REPO tag $TAG (git exit $result)"
fi

# Emit only validated values, so invalid requests never reach subsequent steps.
printf 'dir=%s\nrepo=%s\ntag=%s\nversion=%s\n' "$DIR" "$REPO" "$TAG" "$VERSION" >> "$GITHUB_OUTPUT"
