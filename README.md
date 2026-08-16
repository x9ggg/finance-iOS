# Nine finance

<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="Nine finance：原生 SwiftUI 行情与模拟交易，把多市场行情经由统一 Repository 路由到五区应用界面">
</p>

这是一个采用 Agent Harness Engineering 方法、使用 Matt Pocock Skills 协作开发的原生行情工作台，面向 iOS 开发者与市场研究者：在同一个 SwiftUI 应用里阅读沪深、港股与美股，追踪自选、查看分时和 K 线、浏览市场发现与资讯，并用本地模拟账户练习交易。

> 公开网页数据可能延迟，仅供学习和研究参考，不构成投资建议。所有委托与成交均为本地模拟，不接入任何券商交易通道。

## App 示例

以下截图来自项目当前的 App 界面实现，覆盖从市场总览到个股阅读、搜索和本地模拟交易的主要路径。截图中的行情、时间和来源状态会随运行环境与数据源变化。

<p align="center">
  <img src="./assets/readme/screenshots/home.png" width="31%" alt="Nine finance 首页：指数、市场概览、自选和快捷工具">
  <img src="./assets/readme/screenshots/watchlist.png" width="31%" alt="Nine finance 自选：多市场筛选、走势、价格与涨跌幅">
  <img src="./assets/readme/screenshots/market-ranking.png" width="31%" alt="Nine finance 市场：沪深港美范围切换与排行列表">
</p>
<p align="center">
  <img src="./assets/readme/screenshots/paper-trading.png" width="31%" alt="Nine finance 模拟盘：本地账户、净值、持仓和买卖操作">
  <img src="./assets/readme/screenshots/stock-snapshot.png" width="31%" alt="Nine finance 个股快照：报价指标、K线入口与个股操作">
  <img src="./assets/readme/screenshots/order-book-fund-flow.png" width="31%" alt="Nine finance 个股详情：五档盘口、资金流向和 F10 资料">
</p>
<p align="center">
  <img src="./assets/readme/screenshots/search.png" width="31%" alt="Nine finance 搜索：跨市场代码、名称和自选操作">
</p>

## 一条可信的行情链路

<p align="center">
  <img src="./assets/readme/data-flow.svg" width="100%" alt="数据从东方财富、腾讯财经、Yahoo Finance 和新浪财经进入统一 Repository，再输出带来源和状态的报价、图表、资讯与本地模拟账户">
</p>

界面不直接拼接 URL 或解析响应。每份快照沿着 `AppSettings.repository` 进入页面，并携带实际来源、观测时间、延迟/缓存/离线状态；自动模式按能力和市场回退，手动锁源不会静默混源。

## 开发方法

本项目采用 **Agent Harness Engineering** 工作流，使用 **Matt Pocock Skills** 组织 agent 的上下文、任务拆解与验收，而不是把 agent 当作一次性代码生成器。工程规则和交付记录保留在仓库内，使后续协作者可以复现决策、继续未完成的工作并验证结果。

- **规格先行**：产品目标与约束写在 `.scratch/<feature>/spec.md`，实施拆成带编号、依赖关系和 `Status` 的 issue。
- **过程可追踪**：使用 `map.md` 管理阻塞关系；完成票据补充 `## Answer` 与验收上下文，避免只留下不可解释的代码 diff。
- **仓库级护栏**：`AGENTS.md` 统一约定本地 issue tracker、triage labels 和 domain docs；`docs/agents/` 记录对应的执行规则。
- **领域一致性**：遵循单一上下文与既有术语，遇到缺失概念或架构冲突时先记录决策，不让不同 agent 各自发明同义词。
- **可复验交付**：每个功能以脚本、契约测试、UI 旅程和文档门禁收口；默认 `Finance` scheme 不依赖公网，公网验证单独 opt-in。

## 业务架构

Nine finance 将产品拆成“应用壳层、业务页面、数据底座”三段：用户操作进入 SwiftUI 页面，页面只访问 `AppSettings.repository`，Repository 再按能力、市场和锁源策略访问公开数据源。

| 业务模块 | 代码入口 | 负责内容 |
| --- | --- | --- |
| 应用壳层 | `FinanceApp`、`AppChrome` | 五个持久 Tab、导航栈、统一页头/标签栏、深浅外观 |
| 行情阅读 | `HomeView`、`WatchlistView`、`StockDetailView` | 指数、自选、报价溯源、分时/K 线、盘口与个股资料 |
| 市场发现 | `MarketView`、`MarketDataViews`、`IPOAndLimitUpViews` | 排行、板块、涨跌统计、股池、新股与可转债 |
| 资讯与搜索 | `NewsView`、`SearchView` | 频道资讯、个股新闻、代码/名称/拼音搜索 |
| 模拟交易 | `PaperTradingView`、`PaperTradingAccount` | 本地账户、持仓、限价委托、成交、撤单与净值 |
| 智能分析 | `Finance/Agent/{Core,Bridge,Views}` | 两阶段 K 线分析、出境确认、参考计划与 No-Plan |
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
| 智能分析 | `Finance/Agent` 源码入库、iOS 钥匙串、HTTPS SSE | 移植引擎预计算特征；用户自备 Key；OpenAI 兼容流式协议 |

项目不依赖第三方 SDK、CocoaPods 或 Swift Package；数据源适配器全部位于 `Finance/DataSources/`，页面不会自行拼接 URL 或解析响应。Finance Agent 的移植引擎以源码入库（`Finance/Agent/Core`），不是 CocoaPods / Swift Package 依赖。

## UI 设计

项目 UI 设计使用 **Claude Design** 完成原型探索与交互规格整理，原型来源记录在 [`Finance 新版原型`](.scratch/new-prototype-redesign/spec.md)。Claude Design 不是 App 的运行时依赖；最终界面由 SwiftUI 组件和仓库内的设计令牌实现。

- **视觉基线**：深色 `#0A0B0D`、浅色 `#FBFAF8`，面板、发丝线、文字层级、蓝色强调和琥珀警示均由 `DesignTokens` 管理。
- **行情语汇**：价格与比例使用等宽数字，列表使用密排行和发丝线，涨跌方向同时通过颜色、正负号和箭头表达。
- **交互结构**：原型收敛为首页、自选、市场、模拟盘、设置五个持久 Tab；搜索、资讯、个股详情和市场工具作为二级页面进入。
- **工程落地**：原型中的状态、空态和数据边界被转译为 SwiftUI 的加载、缓存、过期、离线、不支持和失败状态，不把演示数据当作生产行情。

## 产品表面

- **首页**：指数主视觉、市场涨跌概览、快捷工具、自选预览与要闻。
- **自选与市场**：本地持久化自选、沪深港美报价、涨跌/成交/换手排行、行业/概念/地域板块。
- **个股详情**：报价溯源、指标网格、分时、日/周/月 K 线、五档/逐笔、资金流、概况与个股新闻。
- **模拟盘**：本地账户、持仓、限价委托、成交、撤单与净值快照；真实行情缺失时保留空态，不用零值代替。
- **智能分析**：首页、自选、市场、模拟盘页头与个股详情可进入两阶段 K 线分析；首次使用需确认出境范围并可查看本次将发送的完整内容；结论为参考计划，不执行、不联动模拟盘。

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
├── Agent/          智能分析：Core（移植引擎）/ Bridge / Views / Resources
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

## 授权与移植来源

本仓库采用 [Apache-2.0](LICENSE) 授权。Finance Agent 引擎源码入库自作者本人、以 GPL-3.0 发布的独立项目 FA_desktop；该范围由唯一版权人主动重新许可为 Apache-2.0，并非 GPL 的下游再分发。完整来源、文件头审计和维护边界见 [NOTICE](NOTICE)。

## 产品约束

- 缺少可靠来源时保留空态、错误态或不支持态，绝不补零值、占位数字或合成走势。
- 涨跌颜色必须经设计令牌和当前用户约定路由。
- 数据源切换、缓存、解析和指标计算均留在数据层；视图仅通过 `AppSettings.repository` 访问数据。
- 所有新界面文案必须同时提供中文和英文。

## 智能分析（已实现）

Finance Agent 已接入：K 线只经 `AppSettings.repository` 取得，程序先算出指标、逐棒几何、结构辅助块和预填节点，再按阶段一诊断 / 阶段二决策调用用户配置的大模型。界面输出分析结论与参考价位，不生成行情，也不下单。

- **入口**：首页、自选、市场、模拟盘页头胶囊；个股详情页头直达对话。设置页没有入口。
- **知情**：首次分析前确认发送类别与不发送项，并可点开「查看本次将发送的完整内容」核对真实载荷。
- **凭据**：服务商与模型在「设置 → 智能分析」配置；API Key 只进本机钥匙串（仅在设备解锁时可访问），界面不可读回明文。
- **拒绝是正常输出**：数据质量不合格、阶段一闸门等待、阶段二安全闸门否决都会给出标明来源的 No-Plan。
- **已知代价**：与上游副本会漂移；模型产出只有中文（界面外壳仍中英双语）；官方 Anthropic 端点不可用；A 股一字板会被判为平盘；结构辅助块里的「自最近极点回撤」字段标题与含义不符；送给模型的逐棒几何表未截取最近 40 行，阶段一该块约为规格预算的 3 倍（见 [架构](docs/ARCHITECTURE.md) 与 [领域词表](CONTEXT.md)）。对账手段是目录隔离加黄金样本对拍，对拍通过不代表回撤字段正确，也不代表几何表已按窗口截取。
