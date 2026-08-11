#!/bin/sh

set -eu

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

rg -q 'enum ChartCapabilityMatrix' Finance/Services/ChartDomain.swift \
    || fail "ChartCapabilityMatrix is missing"
rg -q 'struct MinuteChartLayout' Finance/Services/ChartDomain.swift \
    || fail "MinuteChartLayout is missing"
rg -q 'struct MinuteInspection' Finance/Services/ChartDomain.swift \
    || fail "MinuteInspection is missing"
rg -q 'struct KLineInspection' Finance/Services/ChartDomain.swift \
    || fail "KLineInspection is missing"
rg -q 'enum ChartSeriesSanitizer' Finance/Services/ChartDomain.swift \
    || fail "ChartSeriesSanitizer is missing"
rg -q 'ChartSelection.clamped' Finance/Components/MinuteChartView.swift \
    || fail "minute chart selection clamping is missing"
rg -q 'ChartSelection.clamped' Finance/Components/KLineChartView.swift \
    || fail "kline chart selection clamping is missing"
rg -q 'accessibilityLabel' Finance/Components/MinuteChartView.swift \
    || fail "minute chart VoiceOver label is missing"
rg -q 'accessibilityLabel' Finance/Components/KLineChartView.swift \
    || fail "kline chart VoiceOver label is missing"
rg -q 'ChartCapabilityMatrix.supportsMinuteDays' Finance/Views/StockDetailView.swift \
    || fail "detail period capability gating is missing"
rg -q 'supportedAdjustments' Finance/Views/StockDetailView.swift \
    || fail "detail adjustment capability gating is missing"
rg -q 'static func assembleFiveDayChart' Finance/DataSources/TencentProvider.swift \
    || fail "five-day parser seam is missing"
rg -q 'static func applyForwardAdjust' Finance/DataSources/YahooFinanceProvider.swift \
    || fail "Yahoo forward-adjust seam is missing"
rg -q 'testMovingAverageLeavesPrefixNilUntilPeriodIsFilled' FinanceTests/ChartingContractTests.swift \
    || fail "indicator contract tests are missing"
rg -q 'testTencentFiveDayUsesEarliestDayPreviousCloseAsBasis' FinanceTests/ChartingContractTests.swift \
    || fail "five-day basis contract test is missing"
rg -q 'testYahooRejectsBackwardAdjustmentAnd120MinuteBars' FinanceTests/ChartingContractTests.swift \
    || fail "Yahoo capability contract test is missing"

if rg -q 'push2his|query1\.finance|ifzqgtimg|qt\.gtimg' Finance/Views Finance/Components; then
    fail "a view or chart component depends directly on a provider-specific endpoint"
fi

jq empty Finance/Resources/Localizable.xcstrings >/dev/null \
    || fail "String Catalog is invalid JSON"
jq -e '
    .strings as $strings
    | ["Long-press chart to inspect", "Long-press and drag to inspect any point", "No intraday data", "No candlestick data"]
    | all(.[]; . as $value | any($strings[]?; .localizations.en.stringUnit.value == $value))
' Finance/Resources/Localizable.xcstrings >/dev/null \
    || fail "English chart localizations are incomplete"

printf 'PASS: chart domain, capability matrix, parsers and VoiceOver contracts\n'
