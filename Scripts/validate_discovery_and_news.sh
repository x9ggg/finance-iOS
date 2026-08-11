#!/bin/sh
set -eu
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
has() { grep -q "$2" "$1" 2>/dev/null || fail "$3"; }

has Finance/Services/DiscoveryLoaders.swift 'enum MarketIndexCatalog' "MarketIndexCatalog is missing"
has Finance/Services/DiscoveryLoaders.swift 'final class HomeDiscoveryLoader' "HomeDiscoveryLoader is missing"
has Finance/Services/DiscoveryLoaders.swift 'final class NewsChannelSession' "NewsChannelSession is missing"
has Finance/Models/MarketContent.swift 'case changeAmount = "涨跌额"' "change-amount ranking type is missing"
has Finance/Models/MarketContent.swift 'case volume = "成交量"' "volume ranking type is missing"
has Finance/DataSources/EastmoneyDiscoverySupport.swift 'static func rankingSort' "ranking sort contract is missing"
has Finance/Views/HomeView.swift 'watchlistPreviewSection' "home watchlist preview is missing"
has Finance/Views/HomeView.swift 'breadthSection' "home market breadth section is missing"
has Finance/Views/NewsView.swift 'news.loadMore' "news load-more control is missing"
has FinanceUITests/FinanceLaunchUITests.swift 'testHomeMarketsNewsAndStockNewsDiscoveryJourney' "home/markets/news UI journey is missing"
has FinanceTests/HomeMarketDiscoveryTests.swift 'testProgressiveLoadPublishesIndicesBeforeSlowNewsFinishes' "progressive home load test is missing"
has FinanceTests/HomeMarketDiscoveryTests.swift 'testLateChannelResponseDoesNotOverwriteCurrentChannel' "news channel isolation test is missing"

jq empty Finance/Resources/Localizable.xcstrings >/dev/null || fail "String Catalog is invalid JSON"
jq -e '
    .strings as $strings
    | ["Watchlist Snapshot", "Load More", "Volume", "Stock News",
       "Switch to Automatic or Eastmoney under Settings → Data Source."]
    | all(.[]; . as $value | any($strings[]?; .localizations.en.stringUnit.value == $value))
' Finance/Resources/Localizable.xcstrings >/dev/null \
    || fail "English discovery localizations are incomplete"

if grep -R -n -E 'https?://' Finance/Views Finance/Components 2>/dev/null | grep -v Binary; then
    fail "a view constructs or embeds a provider URL"
fi

printf 'PASS: home, market discovery and news contracts\n'
