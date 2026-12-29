#!/bin/sh
# Fast targeted verification CLI for local development and AI coding agents.
# Usage: bash scripts/dev-check.sh [guards|core|jdk|integration|consumer|all]
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-guards}"
FLIX_JAR="${FLIX_JAR:-/tmp/flix-web-ci/flix.jar}"

# Prefer Homebrew git/gh/python on macOS when present so sandboxed sessions
# do not hit the system xcode-select shim.
if [ -d /opt/homebrew/bin ]; then
    PATH="/opt/homebrew/bin:$PATH"
    export PATH
fi

run_guards() {
    echo "=== dev-check: guards ==="
    sh "$ROOT/scripts/test-release-preflight.sh"
    sh "$ROOT/scripts/test-fixture-tools.sh"
    python3 "$ROOT/scripts/test-verify-published.py"
    python3 "$ROOT/scripts/test-check-release-sync.py"
    python3 "$ROOT/scripts/check-release-sync.py"
    echo "guards: OK"
}

resolve_jar() {
    FLIX_JAR="$(sh "$ROOT/scripts/resolve-flix-jar.sh" "$FLIX_JAR")"
    export FLIX_JAR
    java -jar "$FLIX_JAR" --version
}

run_core() {
    echo "=== dev-check: core ==="
    (
        cd "$ROOT/packages/flix-web-core"
        java -jar "$FLIX_JAR" check
        java -jar "$FLIX_JAR" test
        bash scripts/check-plain.sh
        java -jar "$FLIX_JAR" build-pkg
    )
    echo "core: OK (artifact/package.fpkg built)"
}

run_jdk() {
    echo "=== dev-check: jdk ==="
    (
        cd "$ROOT/packages/flix-web-jdk"
        java -jar "$FLIX_JAR" check
        java -jar "$FLIX_JAR" test
    )
    echo "jdk: OK"
}

run_integration() {
    echo "=== dev-check: integration ==="
    FLIX_JAR="$FLIX_JAR" bash "$ROOT/scripts/build-integration.sh"
}

run_consumer() {
    echo "=== dev-check: consumer ==="
    FLIX_JAR="$FLIX_JAR" bash "$ROOT/scripts/build-consumer.sh"
}

case "$TARGET" in
    guards)
        run_guards
        ;;
    core)
        resolve_jar
        run_core
        ;;
    jdk)
        resolve_jar
        run_jdk
        ;;
    integration)
        resolve_jar
        run_integration
        ;;
    consumer)
        resolve_jar
        run_consumer
        ;;
    all)
        exec bash "$ROOT/scripts/ci-local.sh"
        ;;
    *)
        echo "usage: bash scripts/dev-check.sh [guards|core|jdk|integration|consumer|all]" >&2
        exit 2
        ;;
esac
