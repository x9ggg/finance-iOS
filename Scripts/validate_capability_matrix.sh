#!/bin/sh

set -eu

MATRIX="${MATRIX:-docs/CAPABILITY_MATRIX.md}"
SOURCES="${SOURCES:-docs/DATA_SOURCES.md}"

if [ ! -f "$MATRIX" ] || [ ! -f "$SOURCES" ]; then
    printf 'FAIL: capability matrix and data-source documentation must exist\n' >&2
    exit 1
fi

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT INT TERM

for marker in 完成 部分 无源 按新版设计下线; do
    grep -Fq "$marker" "$MATRIX" || {
        printf 'FAIL: capability matrix is missing status: %s\n' "$marker" >&2
        exit 1
    }
done

if rg -n 'https?://' "$MATRIX" "$SOURCES" >/dev/null; then
    printf 'FAIL: documentation must not contain full endpoint URLs\n' >&2
    exit 1
fi

printf 'PASS: capability matrix and data-source documentation are complete and redacted\n'
