# 07 — 其余四处入口与个股详情直达

**What to build:** Agent 入口出现在用户实际所在的地方，而不是设计者猜他会去的地方：首页、自选、市场三个根页面的页头都有胶囊；个股详情页的页头也有一个，点它**直接开始分析当前这只股票**，不再走一遍代码输入。从详情页进去的会话，返回时回到那张详情页，而不是一个用户从未见过的代码输入页。代码输入页另开一个搜索选股入口，让"任意股票代码"覆盖港股与美股，而不是悄悄只支持沪深六位。

**Blocked by:** 06 — 曳光弹：模拟盘入口 → 代码输入 → 确认页 → 流式结论。

**Status:** resolved

设置页**不出现** Agent 胶囊——一个配置界面不该提议去分析什么。

- [x] 首页、自选、市场三个根页面的页头出现 Agent 胶囊，形制与模拟盘一致
- [x] 设置页不出现 Agent 胶囊
- [x] 个股详情页页头出现 Agent 胶囊
- [x] 从详情页进入直接开始分析该标的，跳过代码输入
- [x] 从详情页进入的会话，返回时回到该详情页；从代码输入页进入的会话，返回时回到代码输入页
- [x] 系统右滑返回手势在两条路径上均正常
- [x] 代码输入页提供搜索选股入口，复用既有搜索能力，覆盖港股与美股
- [x] 经搜索选中的标的能正常进入分析
- [x] 港美股走通全链路（映射、闸门、编排）——不因入口不同而失效
- [x] UI 旅程测试覆盖五处入口的可达性与详情页直达
- [x] 新增控件具备无障碍标签与稳定标识

## Comments

- 2026-08-14 主调度规划：本票不就地拆分。它是单一加宽切片——把 06 已定型的胶囊 / 代码页 / `AgentAnalysisFlowView` 接到其余入口，并补搜索选股与详情直达。拆开会让「五处入口 + 两条返回路径」失去可独立验收的闭环。08 三来源卡、09 折叠区、10 追问/缓存都不在本票。
- `/implement --effort 4`，4 名评审（N 是评审员数量，不是推理强度）。若 skill 把 effort 4 展开为 5 席，多出的一席只作第二名通用评审，不要再发明第五个轴：
  1. 通用正确性：首页/自选/市场胶囊接线、详情页头胶囊、跳过代码输入、搜索选股后能进入分析
  2. 导航语义：详情进入后返回详情、代码页进入后返回代码页、系统右滑在两条路径上都成立；设置页零胶囊
  3. 测试/夹具：UI 旅程覆盖五处可达 + 详情直达 + 港美搜索进分析；只验可达与呈现；不新增接缝；**禁止加长 `UITestMarketProvider`**；港美 120 根走 `AgentUITestFixtures`
  4. 规格与范围：复用 `AgentEntryCapsule` 与既有 `SearchView`，不要发明第二套选股 UI；决策沿革；07 之外看见只记 Comments
- 实现方必须先读：`spec.md` 的 Out of Scope 与末尾「决策沿革」、本票、`map.md`、02–06 的 Comments/Answer。随后读：`AppChrome.swift`（`appRootChrome` / `appDetailChrome` 的 actions 插槽已在搜索图标左侧；详情页 `appDetailChrome` 已有刷新按钮）、`HomeView.swift` / `WatchlistView.swift` / `MarketView.swift` / `MeView.swift`（设置页保持无 actions）、`StockDetailView.swift`、`PaperTradingView.swift` 的胶囊接线、`AgentEntryCapsule.swift`、`AgentCodeInputView.swift`、`AgentConversationView.swift` 里的 `AgentAnalysisFlowView`（确认与对话是同一页就地切换，返回栈不会夹一层确认页）、`SearchView.swift`（默认 `QuoteNavigationLink` → 详情；Agent 需要选股模式，不得另起一套搜索 UI）、`QuoteNavigationLink`、`AgentSnapshotLoader` / `AgentUITestFixtures`（已按 `security.market` 造 120 根合格窗）、`FinanceLaunchUITests.swift`（已有 `header.action.agent.paper`、`edgeSwipeBack`、`watchlist.row.sh.000001`、`search.result.us.AAPL`、`market.ranking.row.hk.00700`、`header.detail.stock`、`navigation.back`）、`project.pbxproj`（Agent Views 是同步组，新 View 不必手写引用；测试文件才要注册，禁止无语义大段重排）。
- 标识建议沿用 06：`header.action.agent.home` / `.watchlist` / `.markets` / `.paper` / 详情用 `header.action.agent.stock`。搜索入口要有稳定 identifier。新文案中英双语进 `Localizable.xcstrings`。
- 2026-08-14 实现交接：本票只加宽入口与选股，未改 `Finance/DataSources/`、`Finance/Services/`、`Finance/Agent/Core/`，未改 `project.pbxproj`。
  - 胶囊：复用 `AgentEntryCapsule`，页头动作用 `AgentEntryButton`。首页 / 自选 / 市场 / 模拟盘经 `.appRootChrome(section:) { ... }` 接入，宿主页自持 `@State` + `navigationDestination(isPresented:)`（不能把导航状态放进 chrome 的 `AnyView`，否则刷新会丢掉第二次进入）。设置页 `MeView` 仍无 actions。
  - 详情直达：`StockDetailView` 页头胶囊 `header.action.agent.stock` 推入已有 `AgentAnalysisFlowView(security:name:)`，跳过代码输入；刷新按钮保留。确认页与对话页仍是同一视图就地切换。
  - 返回：详情栈是 Detail → Flow；代码页栈是 Code → Flow。搜索选股是代码页上的 `fullScreenCover`，选中后关掉封面再从代码页推入 Flow，因此分析会话的返回目标是代码页而不是搜索页。两条路径的系统右滑均用既有 `edgeSwipeBack` 覆盖。
  - 搜索：给既有 `SearchView` 加 optional `onSelect`。默认 `nil` 仍走 `QuoteNavigationLink` → `StockDetailView`（页头搜索、自选空态不被破坏）。代码页入口 `agent.code.search` 以选股模式打开，港美走 `repository.search`，结果标识仍是 `search.result.us.AAPL` / `search.result.hk.00700`。不要在 `SearchView` 根上再挂 page-level `accessibilityIdentifier`，会吞掉 `market.search`。
  - 港美全链路：不重写映射 / 闸门 / 编排。UI 夹具 120 根仍由 `AgentUITestFixtures.qualityOutcome(for:)` 按 `security.market` 注入。新增契约 `testAgentFixtureQualityOutcomeIsEligibleForHongKongAndUnitedStates`。未加长 `UITestMarketProvider`。
  - 标识：`header.action.agent.home` / `.watchlist` / `.markets` / `.paper` / `.stock`；搜索入口 `agent.code.search`。新文案 `搜索港股 / 美股` 已进 `Localizable.xcstrings`。
  - UI：`testAgentCapsulesAreReachableOnRootTabsExceptSettings`、`testStockDetailAgentEntrySkipsCodeInputAndReturnsToDetail`、`testCodeInputAgentSessionReturnsToCodeInputOnBackAndEdgeSwipe`、`testAgentSearchSelectsUSAndHKStocksAndEntersAnalysis`。
  - 08：生产短路仍在 `AgentSnapshotLoader` + Core `TwoStageOrchestrator`。对话页仍是最小阻断文案 `agent.conversation.blocked`。三来源卡与「客户端从未被调用」专测留给 08。
  - 09：管线 / 流式正文 / 结论标与免责段已在对话页；分析依据折叠区与 16 列宽表未做。
  - 10：未开结果缓存、追问 UI、用量截取；未启用上游 `FreeChatSession` 写盘。确认键仍是 `finance.agent.outbound.confirmed`。
- 2026-08-14 独立验收（另一会话，未改生产代码，不采信实现方自述数字；未动 10/11 未提交稿）：
  - HEAD `5674d47ce69312db8f4d8d1b3e65c86241b2680c`（票据）≠ 06 基线 `084ba4e`。实现提交 `730a21c15332fd9e966e623c5c986cb1a0c1d29e`。工作区相对 HEAD 仅 `10-followups-caching-and-budget.md` / `11-docs-gates-and-final-acceptance.md` 已有未提交修改；无未跟踪生产文件。
  - 设备：iPhone 17 Pro，iOS 26.5（osBuild 23F77），UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`。未使用 iPad。
  - Debug 构建：`** BUILD SUCCEEDED **`。结果包 `/tmp/finance-ticket07-independent-build.xcresult`。
  - 全量默认 `Finance` scheme 测试：`** TEST SUCCEEDED **`。结果包 `/tmp/finance-ticket07-independent-full.xcresult`。`xcrun xcresulttool get test-results summary`：**总计 236 / 通过 233 / 跳过 3 / 失败 0 / 预期失败 0**，`result=Passed`。跳过项为既有三项：`testColdLaunchReportsInteractiveShellWithinOneSecond`、`testIPadUsesCenteredLimitedSingleColumnInLandscape`、`testLiveAshareTracerReachesNormalizedTencentSnapshot`。相对 06 独立验收基线 231 = +4 UI +1 港美夹具契约。
  - `Scripts/verify_finance_agent_core_port.sh` EXIT 0。`Scripts/validate_project_identity.sh` PASS。
  - `git diff 084ba4e -- Finance/DataSources/ Finance/Services/ Finance/Agent/Core/ Finance/DataSources/UITestMarketProvider.swift Finance.xcodeproj/project.pbxproj` 皆空（比到工作区，不只 `084ba4e..HEAD`）。
  - 判定：**PASS**。

  逐条核对（落地物，非自述）：
  - 首页/自选/市场页头胶囊：`HomeView` / `WatchlistView` / `MarketView` 宿主 `@State showsAgent` + `.appRootChrome(section:)` 传入 `AgentEntryButton`，identifier `header.action.agent.home` / `.watchlist` / `.markets`；`navigationDestination` → `AgentCodeInputView`。测试：`testAgentCapsulesAreReachableOnRootTabsExceptSettings`。
  - 设置页无胶囊：`MeView` 仅 `.appRootChrome(section: .settings)`（无 actions）；测试断言 `header.action.agent.{home,watchlist,markets,paper,stock,settings}` 均不存在。
  - 详情页头胶囊：`StockDetailView` `AgentEntryButton(identifier: "header.action.agent.stock")` 与既有 `detail.refresh` 并列。测试：`testStockDetailAgentEntrySkipsCodeInputAndReturnsToDetail`。
  - 详情直达跳过代码页：`StockDetailView.navigationDestination` 推入 `AgentAnalysisFlowView(security:name:)`，不经 `AgentCodeInputView`。测试断言 `agent.code.page` 不出现，进入 `agent.confirm.page` / `agent.conversation.page`。
  - 返回路径：详情栈 Detail → Flow（返回/右滑到 `header.detail.stock`）；代码栈 Code → Flow（返回/右滑到 `agent.code.page`）。测试：`testStockDetailAgentEntrySkipsCodeInputAndReturnsToDetail`、`testCodeInputAgentSessionReturnsToCodeInputOnBackAndEdgeSwipe`（`edgeSwipeBack`）。
  - 搜索选股：`AgentCodeInputView.searchEntry` identifier `agent.code.search`，`fullScreenCover` 打开既有 `SearchView { onSelect }`；选中后关封面再从代码页推 Flow。测试：`testAgentSearchSelectsUSAndHKStocksAndEntersAnalysis`。
  - 默认搜索仍开详情：`SearchView.onSelect` 默认 `nil`；`AppChrome` / 自选空态 `SearchView()` 不传回调，`SearchSecurityRow.rowLink` 走 `QuoteNavigationLink`。既有 `testSearchRedesignSupportsDirectWatchlistActionsRecentViewsAndHistoryChips` 点 `search.result.us.AAPL` 仍到 `header.detail.stock`。
  - 港美全链路：不改映射/闸门/编排。`UITestMarketProvider.universe` 已有 `hk.00700` / `us.AAPL`（本票零 diff）。120 根合格窗由 `AgentUITestFixtures.qualityOutcome(for:)` 按 `security.market` 注入。契约：`testAgentFixtureQualityOutcomeIsEligibleForHongKongAndUnitedStates`。
  - 胶囊视觉只一套：`AgentEntryButton` 仅包装既有 `AgentEntryCapsule`（sparkles + accSoft + acc 描边）。`PaperTradingView` 从 chrome 内 `NavigationLink` 改为宿主 `@State` + 同一按钮。
  - 标识/无障碍：胶囊 `header.action.agent.{home,watchlist,markets,paper,stock}`；搜索入口 `agent.code.search` + `accessibilityLabel`；新文案 `搜索港股 / 美股` 已进 `Localizable.xcstrings`（en: `Search HK / U.S. stocks`）。
  - 08：对话页仍是最小阻断 `agent.conversation.blocked`；无三来源卡。09：无分析依据折叠区 / 16 列宽表。10：无追问 UI / 结果缓存；确认键仍是 `finance.agent.outbound.confirmed`；未启用 `FreeChatSession`。

  硬约束：
  1. 数据层零 diff。K 线只经传入的 `settings.repository`（`AgentSnapshotLoader` → `RepositoryKlineQualityPipeline.fetchAndEvaluate` → `repository.kline`）。
  2. Core 相对 `084ba4e` 零改动。`verify_finance_agent_core_port.sh` 通过。
  3. 无新增返回 String/Data 的 Key 读回 API。`AgentCredentialStore` 明文只在 `authorize` 内使用。
  4. 免责段仍是 `AgentReferencePlanCopy.disclaimer` 应用常量。
  5. 质量不合格：`AgentConversationView.runAnalysis` 遇 `.ineligible` 直接 `return`，不构造 client。闸门 wait/unknown：Core `TwoStageOrchestrator` 既有短路（未改）。
  6. 无新接缝：未新增 `UITEST_*`；`SearchView.onSelect` 是生产选股模式，不是测试钩子。
  7. `UITestMarketProvider` 相对基线无 diff；港美 120 根不靠加长夹具日 K。
- 2026-08-14 主调度把关：HEAD `5674d47` ≠ `084ba4e`；独立全量包数字与验收方一致；禁改目录、工程文件、夹具日 K 均无 diff；抽查胶囊接线 / 详情直达 / SearchView 默认路径后收口。

## Answer

实现提交 `730a21c15332fd9e966e623c5c986cb1a0c1d29e` 完成本票。首页 / 自选 / 市场页头补上与模拟盘同形制的 Agent 胶囊；设置页没有胶囊；个股详情页头胶囊直接进入已有 `AgentAnalysisFlowView`，跳过代码输入。详情进入的会话返回该详情页，代码输入进入的会话返回代码输入页，两条路径的系统右滑均成立。代码输入页用既有 `SearchView` 的 `onSelect` 选股模式覆盖港美，选中后进入分析；默认搜索仍打开详情。未改 DataSources / Services / Core，未加长 `UITestMarketProvider`，未做 08/09/10。

`/implement --effort 4`（通用正确性、导航语义、测试/夹具、规格/范围；skill 第五席并入第二名通用评审）。实现过程中修了两处：SearchView 根 identifier 吞掉 `market.search`；chrome `AnyView` 里的 `NavigationLink` 返回后第二次点不进去，改为宿主页自持导航状态。

实现方设备 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）。编排聚焦 `/tmp/finance-ticket07-orchestration.xcresult` 16/16 通过。相关 UI `/tmp/finance-ticket07-ui.xcresult` 7/7 通过。默认 `Finance` scheme `/tmp/finance-ticket07-full.xcresult`：总计 236 / 通过 233 / 跳过 3 / 失败 0。

独立验收由另一全新会话在同一设备执行。主调度直接重读结果包：构建 `/tmp/finance-ticket07-independent-build.xcresult` 为 `status=succeeded`、0 error；全量 `/tmp/finance-ticket07-independent-full.xcresult` 为总计 236、通过 233、跳过 3、失败 0、预期失败 0，`result=Passed`，设备与 UDID 一致。`Scripts/validate_project_identity.sh` 通过；`Scripts/verify_finance_agent_core_port.sh` 通过；`git rev-parse --short HEAD` = `5674d47` ≠ 06 基线 `084ba4e`；`git diff 084ba4e -- Finance/DataSources Finance/Services Finance/Agent/Core` 为空；`project.pbxproj` 与 `UITestMarketProvider` 相对基线零改动。抽查设置页无胶囊、详情直达 `AgentAnalysisFlowView`、`SearchView.onSelect` 默认仍开详情、只复用 `AgentEntryCapsule`，均与验收项一致。相对 06 验收基线 231 = +4 UI +1 港美夹具契约。
