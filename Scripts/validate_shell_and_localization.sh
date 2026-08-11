#!/bin/sh

set -eu

PROJECT="${PROJECT:-Finance.xcodeproj}"
SCHEME="${SCHEME:-Finance}"
CATALOG="Finance/Resources/Localizable.xcstrings"
INFO_PLIST="Finance/Resources/Info.plist"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

command -v jq >/dev/null 2>&1 || fail "jq is required to validate the String Catalog"
jq empty "$CATALOG" || fail "String Catalog is not valid JSON"
[ "$(jq -r '.sourceLanguage' "$CATALOG")" = "zh-Hans" ] || fail "String Catalog source language must be zh-Hans"

jq -e '
    .strings as $strings
    | ["Home", "Watchlist", "Markets", "Paper", "Settings", "News", "Last", "Gainers", "Headlines",
       "Data Sources", "Quote snapshots / Intraday / Candlesticks", "Options chain / Futures"]
    | all(.[]; . as $value | any($strings[]?; .localizations.en.stringUnit.value == $value))
' "$CATALOG" >/dev/null || fail "one or more required English shell localizations are missing"

grep -q 'enum AppSection' Finance/App/FinanceApp.swift || fail "AppSection shell is missing"
grep -q 'NavigationStack' Finance/App/FinanceApp.swift || fail "modern stack navigation is missing"
grep -q 'case paper' Finance/App/FinanceApp.swift || fail "paper account section is missing from the shell"
# iPad and landscape render the same bounded single column rather than a split view.
grep -q 'AppLayout.maximumColumnWidth' Finance/App/FinanceApp.swift \
    || fail "bounded single-column layout is missing from the shell"
if grep -q 'NavigationSplitView' Finance/App/FinanceApp.swift; then
    fail "shell must render one bounded column on every size class, not a split view"
fi

if rg -q 'NavigationView|navigationViewStyle' Finance/App Finance/Views; then
    fail "legacy SwiftUI navigation remains in the application shell"
fi
if rg -q 'https?://' Finance/App Finance/Views Finance/Components; then
    fail "a view constructs or embeds a provider URL"
fi
if rg -q 'XCRemoteSwiftPackageReference|packageProductDependencies = \([^)]*[^[:space:]][^)]*\)' Finance.xcodeproj/project.pbxproj; then
    fail "third-party Swift package dependency detected"
fi

orientations="$(/usr/libexec/PlistBuddy -c 'Print :UISupportedInterfaceOrientations~ipad' "$INFO_PLIST")"
printf '%s\n' "$orientations" | grep -q 'UIInterfaceOrientationLandscapeLeft' \
    || fail "iPad landscape-left orientation is missing"
printf '%s\n' "$orientations" | grep -q 'UIInterfaceOrientationLandscapeRight' \
    || fail "iPad landscape-right orientation is missing"

settings="$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -sdk iphonesimulator -showBuildSettings 2>/dev/null)"
device_family="$(printf '%s\n' "$settings" | awk -F ' = ' '$1 ~ /^[[:space:]]*TARGETED_DEVICE_FAMILY$/ { print $2; exit }')"
[ "$device_family" = "1,2" ] || fail "target must support iPhone and iPad (got $device_family)"

printf 'PASS: iOS 17 shell, localization and architecture contract\n'
