#!/bin/sh

set -eu

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

has() {
    # $1 pattern, $2 file or dir
    if command -v rg >/dev/null 2>&1; then
        rg -q -- "$1" "$2"
    else
        grep -R -q -E -- "$1" "$2"
    fi
}

has 'enum UnsupportedCapabilityCatalog' Finance/Services/UnsupportedCapabilityCatalog.swift \
    || fail "unsupported capability catalog is missing"
has 'enum SensitiveContentPolicy' Finance/Services/PrivacyDiagnostics.swift \
    || fail "sensitive content policy is missing"
has 'struct DiagnosticReport' Finance/Services/PrivacyDiagnostics.swift \
    || fail "diagnostic report builder is missing"
has 'func clearAll' Finance/Services/ResponseCache.swift \
    || fail "cache clearAll is missing"
has '仅允许 HTTPS' Finance/DataSources/MarketDataProvider.swift \
    || fail "HTTPS-only transport guard is missing"
has 'UnsupportedCatalogView' Finance/Views/MeView.swift \
    || fail "unsupported catalog UI is missing"
has '导出诊断摘要' Finance/Views/MeView.swift \
    || fail "diagnostic export UI is missing"
has 'testCatalogCoversRequiredUnsupportedDomainsWithConcreteFields' FinanceTests \
    || fail "unsupported catalog contract test is missing"
has 'testDiagnosticReportContainsOnlySafeSummaryFields' FinanceTests \
    || fail "diagnostic export contract test is missing"
has 'testInfoPlistHasNoATSExceptions' FinanceTests \
    || fail "ATS exception contract test is missing"

test -f docs/PRIVACY.md || fail "docs/PRIVACY.md is missing"

if command -v rg >/dev/null 2>&1; then
    if rg -n 'https?://' docs/PRIVACY.md docs/DATA_SOURCES.md docs/CAPABILITY_MATRIX.md >/dev/null; then
        fail "privacy/source docs must not contain full endpoint URLs"
    fi
    if rg -q 'Firebase|Sentry|Crashlytics|AppCenter|GoogleAnalytics|CocoaPods' Finance Finance.xcodeproj --glob '!*.md'; then
        fail "third-party analytics/crash SDK references found"
    fi
else
    if grep -n -E 'https?://' docs/PRIVACY.md docs/DATA_SOURCES.md docs/CAPABILITY_MATRIX.md >/dev/null 2>&1; then
        fail "privacy/source docs must not contain full endpoint URLs"
    fi
    if grep -R -E 'Firebase|Sentry|Crashlytics|AppCenter|GoogleAnalytics|CocoaPods' Finance Finance.xcodeproj >/dev/null 2>&1; then
        # Allow matches only inside Markdown documentation text under docs/ already excluded.
        fail "third-party analytics/crash SDK references found"
    fi
fi

if /usr/libexec/PlistBuddy -c 'Print :NSAppTransportSecurity' Finance/Resources/Info.plist >/dev/null 2>&1; then
    fail "Info.plist must not define NSAppTransportSecurity exceptions"
fi

jq empty Finance/Resources/Localizable.xcstrings >/dev/null \
    || fail "String Catalog is invalid JSON"
jq -e '
    .strings as $strings
    | ["Privacy & Diagnostics", "Unsupported Catalog", "Clear Cache", "Export Diagnostics"]
    | all(.[]; . as $value | any($strings[]?; .localizations.en.stringUnit.value == $value))
' Finance/Resources/Localizable.xcstrings >/dev/null \
    || fail "English privacy localizations are incomplete"

printf 'PASS: unsupported catalog, privacy and diagnostics contracts\n'
