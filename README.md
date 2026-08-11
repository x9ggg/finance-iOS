# Nine finance

<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="Nine finance：原生 SwiftUI 行情与模拟交易，把多市场行情经由统一 Repository 路由到五区应用界面">
</p>

面向 iOS 开发者与市场研究者的原生行情工作台：在同一个 SwiftUI 应用里阅读沪深、港股与美股，追踪自选、查看分时和 K 线、浏览市场发现与资讯，并用本地模拟账户练习交易。

> 公开网页数据可能延迟，仅供学习和研究参考，不构成投资建议。所有委托与成交均为本地模拟，不接入任何券商交易通道。

## 一条可信的行情链路

<p align="center">
  <img src="./assets/readme/data-flow.svg" width="100%" alt="数据从东方财富、腾讯财经、Yahoo Finance 和新浪财经进入统一 Repository，再输出带来源和状态的报价、图表、资讯与本地模拟账户">
</p>

界面不直接拼接 URL 或解析响应。每份快照沿着 `AppSettings.repository` 进入页面，并携带实际来源、观测时间、延迟/缓存/离线状态；自动模式按能力和市场回退，手动锁源不会静默混源。

## 业务架构

Nine finance 将产品拆成“应用壳层、业务页面、数据底座”三段：用户操作进入 SwiftUI 页面，页面只访问 `AppSettings.repository`，Repository 再按能力、市场和锁源策略访问公开数据源。

| 业务模块 | 代码入口 | 负责内容 |
| --- | --- | --- |
| 应用壳层 | `FinanceApp`、`AppChrome` | 五个持久 Tab、导航栈、统一页头/标签栏、深浅外观 |
| 行情阅读 | `HomeView`、`WatchlistView`、`StockDetailView` | 指数、自选、报价溯源、分时/K 线、盘口与个股资料 |
| 市场发现 | `MarketView`、`MarketDataViews`、`IPOAndLimitUpViews` | 排行、板块、涨跌统计、股池、新股与可转债 |
| 资讯与搜索 | `NewsView`、`SearchView` | 频道资讯、个股新闻、代码/名称/拼音搜索 |
| 模拟交易 | `PaperTradingView`、`PaperTradingAccount` | 本地账户、持仓、限价委托、成交、撤单与净值 |
| 数据底座 | `AppSettings.repository`、`DataSources/`、`Services/` | 能力路由、缓存合并、回退、来源诊断与隐私边界 |

## 技术栈

| 技术层 | 采用技术 | 在项目中的作用 |
| --- | --- | --- |
| 平台与语言 | iOS 17+、Swift 5 语言模式、Xcode 工程 | 原生移动端运行环境与编译入口 |
| 表现层 | SwiftUI、Canvas/Path、UIKit | 页面、五区导航、分时/K 线自绘与系统手势衔接 |
| 状态与持久化 | `@State`/`@StateObject`、`@EnvironmentObject`、SwiftData、`@AppStorage` | 页面状态、全局设置、自选/浏览历史与缓存元数据 |
| 网络与连接 | Foundation `URLSession`、`Network` `NWPathMonitor`、HTTPS | 访问公开数据源、识别离线状态并保持系统证书校验 |
| 数据层 | `MarketDataProvider`、`ResilientMarketDataProvider`、`CachedDataProvider`、`ResponseCache` | 标准化领域模型、按能力回退、TTL 缓存、请求合并与 stale-while-revalidate |
| 测试与验收 | XCTest、`FinanceTests`、`FinanceUITests`、fixture、`FinanceLiveTests` | 离线契约/解析/路由测试、UI 旅程与按需公网验证 |
| 本地化与诊断 | `Localizable.xcstrings`、Accessibility 标识、OSLog、`PrivacyRedactor` | 中英文文案、辅助功能、脱敏日志与可导出诊断摘要 |

项目不依赖第三方 SDK、CocoaPods 或 Swift Package；数据源适配器全部位于 `Finance/DataSources/`，页面不会自行拼接 URL 或解析响应。

## 产品表面

- **首页**：指数主视觉、市场涨跌概览、快捷工具、自选预览与要闻。
- **自选与市场**：本地持久化自选、沪深港美报价、涨跌/成交/换手排行、行业/概念/地域板块。
- **个股详情**：报价溯源、指标网格、分时、日/周/月 K 线、五档/逐笔、资金流、概况与个股新闻。
- **模拟盘**：本地账户、持仓、限价委托、成交、撤单与净值快照；真实行情缺失时保留空态，不用零值代替。

## 为什么这样做

- **统一边界**：View 和 Component 只渲染与交互；Provider 路由、缓存、解析和指标计算留在数据层。
- **可解释的失败**：数据不可用时明确区分 `cached`、`stale`、`offline`、`unsupported` 与 `failed`，不伪造走势或专有指标。
- **原生而克制**：SwiftUI、系统字体、设计令牌、深浅外观和辅助功能标识组成完整表现层，不依赖第三方 SDK 或 CocoaPods。

## 运行

```bash
open Finance.xcodeproj

xcodebuild -project Finance.xcodeproj -scheme Finance \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```

默认 `Finance` scheme 使用离线领域契约和 fixture 驱动的 UI 旅程，不访问公网。公网验证位于独立的 `FinanceLiveTests` scheme，按需运行，不参与常规门禁。

验证发布门禁与完整测试：

```bash
./Scripts/validate_release_gates.sh

xcodebuild -project Finance.xcodeproj -scheme Finance \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

## 工程结构

```text
Finance/
├── App/            入口与五区应用壳层
├── Components/     图表与可复用行情组件
├── DataSources/    Provider 路由、请求与解析
├── Models/         证券、报价、图表与市场内容模型
├── Services/       Repository、缓存、设置、自选和诊断
├── Views/          页面与表现层状态
└── Resources/      本地化与应用资源
```

## 能力边界

没有可靠、免费且适合移动端直接接入的来源时，应用会保留真实限制说明：Level-2 深度行情、期权/期货、授权实时推送、VIP 内容与厂商专有指标不以占位数据伪装成已支持能力。详细交付状态见 [产品能力矩阵](docs/CAPABILITY_MATRIX.md) 和 [数据源说明](docs/DATA_SOURCES.md)。

其他工程文档：

- [架构与发布门禁](docs/ARCHITECTURE.md)
- [验收记录](docs/ACCEPTANCE.md)
- [隐私与诊断](docs/PRIVACY.md)
- [设计系统](docs/DESIGN_SYSTEM.md)

## 产品约束

- 缺少可靠来源时保留空态、错误态或不支持态，绝不补零值、占位数字或合成走势。
- 涨跌颜色必须经设计令牌和当前用户约定路由。
- 数据源切换、缓存、解析和指标计算均留在数据层；视图仅通过 `AppSettings.repository` 访问数据。
- 所有新界面文案必须同时提供中文和英文。

## TODO

- **Finance Agent**：在 App 中引入 AI 辅助决策能力。仅从已确认的行情数据提供方获取 K 线，将结构化 K 线数据与程序预计算特征输入大模型，按「市场诊断 → 交易决策」两阶段完成分析；界面只输出分析结论与参考价位，不生成或补全行情数据，也不直接执行交易。
