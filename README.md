# Nine finance

<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="Nine finance：原生 SwiftUI 多市场参考行情与本地模拟交易工作台">
</p>

原生 SwiftUI 多市场参考行情与本地模拟交易工作台（沪深 / 港股 / 美股）。

> 公开网页数据可能延迟，仅供学习与研究参考，不构成投资建议。所有委托与成交均为本地模拟，不接入任何券商交易通道。

## 界面预览

<p align="center">
  <img src="./assets/readme/screenshots/home.png" width="31%" alt="首页：指数、市场概览、自选和快捷工具">
  <img src="./assets/readme/screenshots/watchlist.png" width="31%" alt="自选：多市场筛选、走势、价格与涨跌幅">
  <img src="./assets/readme/screenshots/market-ranking.png" width="31%" alt="市场：沪深港美范围切换与排行列表">
</p>
<p align="center">
  <img src="./assets/readme/screenshots/paper-trading.png" width="31%" alt="模拟盘：本地账户、净值、持仓和买卖操作">
  <img src="./assets/readme/screenshots/stock-snapshot.png" width="31%" alt="个股快照：报价指标、K线入口与个股操作">
  <img src="./assets/readme/screenshots/order-book-fund-flow.png" width="31%" alt="个股详情：五档盘口、资金流向和 F10 资料">
</p>
<p align="center">
  <img src="./assets/readme/screenshots/search.png" width="31%" alt="搜索：跨市场代码、名称和自选操作">
</p>

<p align="center">
  <img src="./assets/readme/data-flow.svg" width="100%" alt="多市场公开数据源经统一 Repository 输出带溯源状态的报价、图表、资讯与本地模拟账户">
</p>

## 构建与校验

```bash
./Scripts/lint_architecture.sh
./Scripts/verify_finance_agent_core_port.sh
./Scripts/run_host_tests.sh

xcodebuild -project Finance.xcodeproj -scheme Finance \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build-for-testing
```

默认 `Finance` scheme 与 `run_host_tests.sh` 仅运行离线契约与 fixture 旅程；公网数据源探针位于独立的 `FinanceLiveTests` scheme（或运行 `RUN_LIVE_PROVIDER_TESTS=1 ./Scripts/run_host_tests.sh FinanceTests/LiveProviderContractTests.swift`）。

## 许可

采用 [Apache-2.0](LICENSE) 授权；移植组件来源与重新许可声明见 [NOTICE](NOTICE)。
