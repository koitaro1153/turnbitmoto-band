#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ "$(uname -s)" == Linux ]]; then
    if [[ -n "${SQLITE3_INCLUDE_DIR:-}" ]]; then
        set -- "$@" -Xcc "-I$SQLITE3_INCLUDE_DIR"
    fi
    if [[ -n "${SQLITE3_LIBRARY_DIR:-}" ]]; then
        set -- "$@" -Xlinker "-L$SQLITE3_LIBRARY_DIR"
    fi
fi

exec swift test "$@"
