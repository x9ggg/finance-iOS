#!/bin/sh

set -eu

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

test -f Finance/Services/UnsupportedCapabilityCatalog.swift \
    || fail "UnsupportedCapabilityCatalog.swift is missing"
test -f Finance/Services/ChartDomain.swift \
    || fail "ChartDomain.swift is missing"

for cat in level2Depth optionsFutures specialSecurities proprietaryIndicators platformContent realtimePush; do
    grep -Fq "case $cat" Finance/Services/UnsupportedCapabilityCatalog.swift \
        || fail "UnsupportedCapabilityCatalog missing category $cat"
done

for doc in docs/CAPABILITY_MATRIX.md docs/DATA_SOURCES.md; do
    if [ -f "$doc" ]; then
        if grep -n -E 'https?://' "$doc" >/dev/null 2>&1; then
            fail "documentation must not contain full endpoint URLs ($doc)"
        fi
    fi
done

printf 'PASS: capability and unsupported-catalog contracts verified\n'
