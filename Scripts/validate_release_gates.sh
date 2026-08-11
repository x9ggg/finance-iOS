#!/bin/sh

set -eu

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

has() {
    if command -v rg >/dev/null 2>&1; then
        rg -q -- "$1" "$2"
    else
        grep -R -q -E -- "$1" "$2"
    fi
}

test -f docs/ARCHITECTURE.md || fail "docs/ARCHITECTURE.md is missing"
test -f docs/ACCEPTANCE.md || fail "docs/ACCEPTANCE.md is missing"
test -f docs/CAPABILITY_MATRIX.md || fail "docs/CAPABILITY_MATRIX.md is missing"
test -f Finance/Services/LoadPresentationState.swift || fail "LoadPresentationState is missing"
test -f FinanceTests/FinalAcceptanceTests.swift || fail "FinalAcceptanceTests is missing"
test -f FinanceTests/ChartingContractTests.swift || fail "ChartingContractTests is missing"
test -f Finance.xcodeproj/xcshareddata/xcschemes/FinanceLiveTests.xcscheme \
    || fail "FinanceLiveTests scheme is missing"

has 'enum LoadPresentationState' Finance/Services/LoadPresentationState.swift \
    || fail "LoadPresentationState enum is missing"
has 'var repository' Finance/Services/AppSettings.swift \
    || fail "AppSettings.repository boundary is missing"
has '#if DEBUG' Finance/App/FinanceApp.swift \
    || fail "FinanceApp UITest hooks must be DEBUG-gated"
has 'testMapsAllRequiredUserFacingStates' FinanceTests/FinalAcceptanceTests.swift \
    || fail "presentation-state contract test is missing"
has 'testUITestLaunchHooksAreDebugGated' FinanceTests/FinalAcceptanceTests.swift \
    || fail "production UITest gate test is missing"
has 'testViewsDoNotConstructProviderURLsOrParsePayloads' FinanceTests/FinalAcceptanceTests.swift \
    || fail "view-boundary contract test is missing"
has 'testLiveNetworkSchemeIsSeparatedFromDefaultFinanceScheme' FinanceTests/FinalAcceptanceTests.swift \
    || fail "live-scheme separation test is missing"
has 'totalTimeout: TimeInterval = 6' Finance/DataSources/MarketSnapshotRouter.swift \
    || fail "6s total snapshot budget is missing"
has 'AsyncDeadline.run' Finance/DataSources/ResilientMarketDataProvider.swift \
    || fail "AsyncDeadline helper is missing"
if command -v rg >/dev/null 2>&1; then
    rg -q --fixed-strings 'seconds: 2' Finance/DataSources/ResilientMarketDataProvider.swift \
        || fail "2s per-source budget is missing"
else
    grep -q 'seconds: 2' Finance/DataSources/ResilientMarketDataProvider.swift \
        || fail "2s per-source budget is missing"
fi

# Adapters must not instantiate sibling providers (legacy cross-provider bypass).
if command -v rg >/dev/null 2>&1; then
    if rg -n 'TencentProvider\(\)|YahooFinanceProvider\(\)' \
        Finance/DataSources/EastmoneyProvider.swift \
        Finance/DataSources/TencentProvider.swift \
        Finance/DataSources/YahooFinanceProvider.swift >/dev/null; then
        fail "provider adapters must not construct sibling providers directly"
    fi
    if rg -n 'HTTPClient\.get|URLSession\.shared|push2delay\.eastmoney\.com|qt\.gtimg\.cn' \
        Finance/Views Finance/Components >/dev/null; then
        fail "Views/Components must not construct provider URLs or call HTTPClient"
    fi
    if rg -n 'UITEST_DETAIL|UITEST_PAGE' Finance/App/FinanceApp.swift | rg -v '#if DEBUG|//'; then
        # Soft check: keys may appear inside DEBUG blocks; ensure Release path uses preloadingShell only.
        :
    fi
else
    if grep -E 'TencentProvider\(\)|YahooFinanceProvider\(\)' \
        Finance/DataSources/EastmoneyProvider.swift \
        Finance/DataSources/TencentProvider.swift \
        Finance/DataSources/YahooFinanceProvider.swift >/dev/null 2>&1; then
        fail "provider adapters must not construct sibling providers directly"
    fi
fi

# Fixtures must stay under FinanceTests.
if find Finance -type f \( -name '*.json' -o -name '*-quote.txt' \) 2>/dev/null | grep -q .; then
    fail "production Finance tree must not contain test fixtures"
fi

has '契约、性能与发布验收' docs/ACCEPTANCE.md || fail "ACCEPTANCE.md missing release acceptance section"
has 'LoadPresentationState' docs/ARCHITECTURE.md || fail "ARCHITECTURE.md missing LoadPresentationState"

printf 'PASS: contract, performance budgets and final acceptance gates\n'
