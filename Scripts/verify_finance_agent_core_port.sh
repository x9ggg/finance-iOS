#!/bin/bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
upstream_root="${1:-/Users/nineofour/MyProject/FinanceAgent/FA_desktop/Sources/FinanceAgent}"
core_root="$repo_root/Finance/Agent/Core"

(cd "$repo_root" && shasum -a 256 -c Scripts/core_freeze.sha256 >/dev/null)
echo "Verified 83 frozen Core Swift & prompt files against Scripts/core_freeze.sha256."

if [ ! -d "$upstream_root" ]; then
    exit 0
fi

audit_tmp="$(mktemp -d)"
trap 'rm -rf "$audit_tmp"' EXIT

verified=0
while IFS= read -r local_file; do
    relative="${local_file#$core_root/}"
    case "$relative" in
        AI/*) upstream_relative="$relative" ;;
        Data/AgentIndicators.swift) upstream_relative="Data/Indicators.swift" ;;
        Data/*) upstream_relative="$relative" ;;
        Models/*) upstream_relative="$relative" ;;
        Records/*) upstream_relative="$relative" ;;
        Util/*) upstream_relative="$relative" ;;
        *) echo "Unmapped Core source: $relative" >&2; exit 1 ;;
    esac

    upstream_file="$upstream_root/$upstream_relative"
    test -f "$upstream_file" || { echo "Missing upstream source: $upstream_file" >&2; exit 1; }

    normalized="$audit_tmp/$(printf '%s' "$relative" | tr '/' '_')"
    perl -pe \
        's/\bAgentCoreSettings\b/AppSettings/g;
         s/\bAgentCorePaths\b/AppPaths/g;
         s/\bAgentIndicators\b/Indicators/g;
         s/\bAgentDataSourceError\b/DataSourceError/g' \
        "$local_file" > "$normalized"

    if ! cmp -s "$normalized" "$upstream_file"; then
        echo "Unexpected Core difference: $relative -> $upstream_relative" >&2
        diff -u "$upstream_file" "$normalized" || true
        exit 1
    fi
    verified=$((verified + 1))
done < <(find "$core_root" -type f -name '*.swift' | LC_ALL=C sort)

test "$verified" -eq 32 || {
    echo "Expected 32 ported Core Swift files, verified $verified" >&2
    exit 1
}

diff -qr "$upstream_root/Resources/prompts" "$repo_root/Finance/Agent/Resources/prompts"
diff -qr "$upstream_root/Resources/prompts_internal" "$repo_root/Finance/Agent/Resources/prompts_internal"

echo "Verified $verified Core Swift files and both prompt directories against FA_desktop."
