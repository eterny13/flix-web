#!/bin/sh
# ci-local.sh — runs the same checks as CI locally.
# Usage: bash scripts/ci-local.sh
#   FLIX_JAR=/path/to/flix.jar bash scripts/ci-local.sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FLIX_JAR="${FLIX_JAR:-/tmp/flix-web-ci/flix.jar}"

if [ ! -f "$FLIX_JAR" ]; then
    mkdir -p "$(dirname "$FLIX_JAR")"
    echo "Downloading flix.jar 0.81.0 to $FLIX_JAR ..."
    curl -L -o "$FLIX_JAR" "https://github.com/flix/flix/releases/download/v0.81.0/flix.jar"
fi
java -jar "$FLIX_JAR" --version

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
