#!/bin/sh
# ci-local.sh — runs the same checks as CI locally.
# Usage: bash scripts/ci-local.sh
#   FLIX_JAR=/path/to/flix.jar bash scripts/ci-local.sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FLIX_JAR="${FLIX_JAR:-/tmp/flix-web-ci/flix.jar}"

FLIX_JAR="$(sh "$ROOT/scripts/resolve-flix-jar.sh" "$FLIX_JAR")"
java -jar "$FLIX_JAR" --version

echo "=== release preflight tests ==="
sh "$ROOT/scripts/test-release-preflight.sh"
sh "$ROOT/scripts/test-fixture-tools.sh"
python3 "$ROOT/scripts/test-verify-published.py"
python3 "$ROOT/scripts/test-check-release-sync.py"
python3 "$ROOT/scripts/check-release-sync.py"

echo "=== job: core ==="
cd "$ROOT/packages/flix-web-core"
java -jar "$FLIX_JAR" check
java -jar "$FLIX_JAR" test
bash scripts/check-plain.sh
java -jar "$FLIX_JAR" build-pkg
echo "core: OK (artifact/package.fpkg built)"

echo "=== job: integration ==="
FLIX_JAR="$FLIX_JAR" bash "$ROOT/scripts/build-integration.sh"

echo "=== job: jdk ==="
cd "$ROOT/packages/flix-web-jdk"
java -jar "$FLIX_JAR" check
java -jar "$FLIX_JAR" test
echo "jdk: OK"

echo "=== job: consumer ==="
FLIX_JAR="$FLIX_JAR" bash "$ROOT/scripts/build-consumer.sh"

echo "=== ci-local: DONE ==="
