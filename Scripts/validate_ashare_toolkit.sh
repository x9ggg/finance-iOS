#!/bin/sh
set -eu
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

rg -q 'enum AShareToolkitParsers' Finance/DataSources/AShareToolkitParsers.swift \
  || fail "AShareToolkitParsers is missing"
rg -q 'static func parseEastmoneyOrderBook' Finance/DataSources/AShareToolkitParsers.swift \
  || fail "order-book parser is missing"
rg -q 'static func parseTickTrades' Finance/DataSources/AShareToolkitParsers.swift \
  || fail "tick parser is missing"
rg -q 'static func parseStockPoolItems' Finance/DataSources/AShareToolkitParsers.swift \
  || fail "stock-pool parser is missing"
rg -q 'static func parseIPOCalendarRows' Finance/DataSources/AShareToolkitParsers.swift \
  || fail "IPO parser is missing"
rg -q 'static func aggregateMarketBreadth' Finance/DataSources/AShareToolkitParsers.swift \
  || fail "breadth aggregator is missing"
rg -q 'static func parseHSGTSummary' Finance/DataSources/AShareToolkitParsers.swift \
  || fail "HSGT parser is missing"
rg -q 'northboundNetBuyDiscontinued' Finance/Models/MarketContent.swift \
  || fail "northbound disclosure flag is missing"
rg -q 'methodologyNote' Finance/Models/MarketContent.swift \
  || fail "breadth methodology note is missing"
rg -q 'testEastmoneyOrderBookConvertsLotsToSharesAndKeepsLevelOrder' FinanceTests \
  || fail "order-book contract test is missing"
rg -q 'testTickTradeDirectionPriceVolumeAndNewestFirst' FinanceTests \
  || fail "tick contract test is missing"
rg -q 'testHSGTSummaryUsesPublicFieldsAndKeepsNorthNetBuyUnavailable' FinanceTests \
  || fail "HSGT contract test is missing"
rg -q 'parseOrderBook\(d, market' Finance/DataSources/EastmoneyProvider.swift \
  || fail "Eastmoney quoteDetail does not use shared order-book parser"
rg -q 'parseTickTrades\(details' Finance/DataSources/EastmoneyProvider.swift \
  || fail "Eastmoney ticks do not use shared parser"

if rg -q 'push2ex|push2delay|datacenter-web|hq\.sinajs' Finance/Views; then
  fail "a view depends directly on a provider-specific endpoint"
fi

printf 'PASS: A-share market toolkit parsers, contracts and wiring\n'
