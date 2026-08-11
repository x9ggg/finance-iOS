#!/bin/sh

set -eu

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

rg -U -q '@Model[[:space:]]*\nfinal class WatchlistRecord' Finance/Services/WatchlistStore.swift \
    || fail "SwiftData watchlist model is missing"
rg -q 'final class BrowsingHistoryRecord' Finance/Services/WatchlistStore.swift \
    || fail "SwiftData browsing-history model is missing"
rg -q 'final class CacheMetadataRecord' Finance/Services/WatchlistStore.swift \
    || fail "SwiftData cache-metadata model is missing"
rg -q 'MarketSnapshotRouter' Finance/DataSources/MarketSnapshotRouter.swift \
    || fail "snapshot router is missing"
rg -q 'attemptTimeout: TimeInterval = 2' Finance/DataSources/MarketSnapshotRouter.swift \
    || fail "two-second provider attempt budget is missing"
rg -q 'totalTimeout: TimeInterval = 6' Finance/DataSources/MarketSnapshotRouter.swift \
    || fail "six-second terminal budget is missing"
rg -q 'fetchStaleWhileRevalidate' Finance/Services/ResponseCache.swift \
    || fail "stale-while-revalidate cache path is missing"
rg -q 'circuitFailureThreshold' Finance/DataSources/MarketSnapshotRouter.swift \
    || fail "circuit breaker policy is missing"
rg -q 'testThreeMarketSearchAddRefreshDetailAndDeleteJourney' FinanceUITests \
    || fail "three-market UI journey is missing"
rg -q 'testCancellationPreventsLateSnapshotDelivery' FinanceTests \
    || fail "cancellation contract test is missing"
rg -q 'testTencentShortNewListingSnapshotDoesNotRequireValuationFields' FinanceTests \
    || fail "new-listing snapshot contract is missing"

jq empty Finance/Resources/Localizable.xcstrings >/dev/null \
    || fail "String Catalog is invalid JSON"
jq -e '
    .strings as $strings
    | ["Currency", "Cached", "Offline Cache", "Searching…"]
    | all(.[]; . as $value | any($strings[]?; .localizations.en.stringUnit.value == $value))
' Finance/Resources/Localizable.xcstrings >/dev/null \
    || fail "English status localizations are incomplete"

if rg -q 'push2his|query1\.finance|qt\.gtimg' Finance/Views; then
    fail "a view depends directly on a provider-specific endpoint"
fi

printf 'PASS: persistence, routing, resilience and UI contracts\n'
