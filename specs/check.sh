#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "==> Running ResetClaim trace validator self-test"
python3 "$SCRIPT_DIR/validate_trace.py" --self-test

TLA_JAR=""
if [[ -n "${TLA2TOOLS_JAR:-}" && -f "${TLA2TOOLS_JAR}" ]]; then
    TLA_JAR="${TLA2TOOLS_JAR}"
else
    for candidate in \
        "$SCRIPT_DIR/tla2tools.jar" \
        "/usr/local/lib/tla2tools.jar" \
        "/opt/homebrew/share/tla2tools.jar" \
        "${HOME}/.local/lib/tla2tools.jar"
    do
        if [[ -f "$candidate" ]]; then
            TLA_JAR="$candidate"
            break
        fi
    done
fi

if command -v java >/dev/null 2>&1 && [[ -n "$TLA_JAR" ]]; then
    echo "==> Running TLC model checker on ResetClaim.tla using $TLA_JAR"
    META_DIR="$(mktemp -d)"
    trap 'rm -rf "$META_DIR"' EXIT
    java -XX:+UseParallelGC -cp "$TLA_JAR" tlc2.TLC \
        -deadlock \
        -workers auto \
        -metadir "$META_DIR" \
        -config "$SCRIPT_DIR/ResetClaim.cfg" \
        "$SCRIPT_DIR/ResetClaim.tla"
else
    echo "==> Skipping TLC model checker (java or tla2tools.jar not found; set TLA2TOOLS_JAR to enable)"
fi
