#!/usr/bin/env bash
# Compile and run MandarinDesk unit tests.
# Excludes UI sources (main.swift, AppDelegate, MainViewController, Win95).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(dirname "$SCRIPT_DIR")/Sources"
TMPBIN=$(mktemp -d)
BIN="$TMPBIN/mandarin_tests"
trap 'rm -rf "$TMPBIN"' EXIT

echo "Compiling..."
swiftc \
    -module-cache-path /tmp/MandarinDeskTestModuleCache \
    "$SRC/Models.swift" \
    "$SRC/Win95.swift" \
    "$SRC/SpeechManager.swift" \
    "$SRC/PracticeSession.swift" \
    "$SCRIPT_DIR/TestRunner.swift" \
    -o "$BIN"

echo "Running tests..."
"$BIN"
