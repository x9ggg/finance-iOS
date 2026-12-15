# Nine finance

<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="Nine finance：原生 SwiftUI 多市场行情、双阶段 AI 诊断与本地模拟交易工作台">
</p>

原生 SwiftUI 多市场参考行情、双阶段智能分析（BYOK）与本地模拟交易工作台（沪深 / 港股 / 美股）。

> 公开网页数据可能延迟，智能分析输出与参考计划仅供学习与研究复盘，不构成投资建议。所有委托与成交均为本地模拟，不接入任何券商交易通道，且智能分析与本地模拟盘账本严格隔离。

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

## 数据路由与分析边界

<p align="center">
  <img src="./assets/readme/data-flow.svg" width="100%" alt="多市场公开数据源经统一 Repository 与闭合 K 线门禁输出可溯源行情、双阶段 AI 诊断历史与本地模拟账户">
</p>

- **统一行情边界（沪深 / 港股 / 美股）**：所有行情能力统一经 `AppSettings.repository` 按市场与锁源策略路由（单源 `2s`、总预算 `6s`），附带来源与观测时间；缺失行情或已停供字段严格保持 `nil` / `"--"`，绝不伪造 `0` 或合成序列。
- **双阶段智能分析与本地复盘（BYOK）**：闭合日 K 线经质量门禁与首次出站载荷确认后，执行阶段一周期/方向诊断与阶段二程序安全门参考计划；支持基于当次快照的多轮追问、返回看图后的已完成会话驻留（可显式触发重新分析），以及本地 `AnalysisTrace`（SHA-256 完整性校验）只读详情回看、单条清理与最新参考现价对比。API Key 仅保存在系统 Keychain，不引入任何第三方分析或遥测 SDK。
- **本地模拟盘**：独立维护本地资金、持仓、挂单及 A 股整手/佣金/印花税/过户费试算，与智能分析结果零自动下单耦合。

## 构建与校验

```bash
./Scripts/lint_architecture.sh
./Scripts/verify_finance_agent_core_port.sh
./Scripts/run_host_tests.sh

xcodebuild -project Finance.xcodeproj -scheme Finance \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build-for-testing
```

默认 `Finance` scheme、`run_host_tests.sh` 与主 CI（`.github/workflows/ci.yml`）在 `SWIFT_STRICT_CONCURRENCY = complete` 及零告警门禁下仅运行离线契约与 fixture 旅程；公网数据源探针位于独立的 `FinanceLiveTests` scheme 与定时巡检工作流（`.github/workflows/live-canary.yml`，或本地运行 `RUN_LIVE_PROVIDER_TESTS=1 ./Scripts/run_host_tests.sh FinanceTests/LiveProviderContractTests.swift`）。

## 许可

采用 [Apache-2.0](LICENSE) 授权；移植组件来源与重新许可声明见 [NOTICE](NOTICE)。
