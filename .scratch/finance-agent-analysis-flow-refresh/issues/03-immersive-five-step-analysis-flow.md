# 03 — 沉浸式五步分析目的页

**What to build:** 用户进入分析目的页后看到与批准设计一致的沉浸式页面：该目的页隐藏全局 Tab Bar，页头显示真实股票和模型，五步管线卡片按实际运行状态更新，底部追问输入区从页面开始就稳定占位。返回按钮和系统侧滑继续回到用户真实的来源页面。

**Blocked by:** 02 — K 线非阻断诊断与 20 根边界.

**Status:** resolved

- [x] `AgentAnalysisFlow` 的数据出境确认态和正式分析态都隐藏自定义全局 Tab Bar。
- [x] 代码输入页、个股详情页和其它页面继续保留原有 Tab Bar 行为。
- [x] 从个股详情进入后，返回按钮和系统侧滑都回到该详情；从代码输入进入后，两者都回到代码输入。
- [x] 页头动态显示股票名称，以及市场、代码和当前模型组成的副标题；不得硬编码设计示例内容。
- [x] 分析管线以带边框、圆角和分隔线的完整卡片呈现，并动态显示当前模型。
- [x] 管线恰好包含模型服务配置、读取日 K、本地特征计算、阶段一、阶段二五行。
- [x] 每行使用等待、进行中、完成、已跳过、失败之一，并显示实际根数、“部分完成”或“建议观望”等细节。
- [x] 模型服务配置步骤只检查本地配置，不在页面进入时增加额外网络/API Key 测试请求。
- [x] 阶段一 wait/unknown 显示“完成 · 建议观望”，阶段二显示“已跳过”；阶段二安全否决不显示为传输失败。
- [x] 状态变化由真实运行事件驱动；Repository 缓存命中可以快速完成读取，但不得播放虚假进度。
- [x] 底部胶囊输入框和圆形发送按钮始终可见并遵守键盘及安全区；基础分析完成前保持禁用。
- [x] 页面和新增控件具备稳定无障碍标识、可理解标签和不小于既有触控目标的点击区域。
- [x] fixture 驱动 UI 旅程覆盖 Tab Bar 隐藏、两种来源的返回路径、五行状态和分析中输入框禁用。

## Comments

- 2026-08-14 暂行实现记录（未独立验收，不是 Answer）：
  - 实现提交：`e03f26c1da97b9ab2c850acb79716d0a6f6aada3`
  - `/implement`：`spawn_subagent` 运行时不可用，本会话按 implementer / general / tests / plan-alignment persona 与 artifact 走完 1 轮、0 open。
  - `/code-review` 固定点 `30c71890dc2c9b6577a66e216a0b68529b673a2f`：无结构性回归。
  - 改动文件：
    - `Finance/App/FinanceApp.swift` — 目的页隐藏自定义 Tab Bar，并锁住当前 section
    - `Finance/Components/AppChrome.swift` — `hidesAppTabBar` PreferenceKey / 环境值
    - `Finance/Agent/Views/AgentConversationView.swift` — 动态页头、订阅 runner 进度、输入区始终占位
    - `Finance/Agent/Views/AgentAnalysisPipelineCard.swift` — 五步卡片
    - `Finance/Agent/Views/AgentFollowUpBar.swift` — 胶囊输入 + 圆形发送
    - `Finance/Agent/Bridge/AgentAnalysisResultCache.swift` — wait/unknown → `建议观望`，阶段二 skipped → `已跳过`
    - `Finance/Agent/Bridge/AgentUITestFixtures.swift` / `AgentReplayStreamingClient.swift` — `UITEST_AGENT_HOLD`
    - `FinanceUITests/FinanceLaunchUITests.swift`、`FinanceTests/FinanceAgentFollowUpCacheTests.swift`
    - `Finance/Resources/Localizable.xcstrings` — 仅提交本票 chrome key
  - UI 旅程（iPhone Air，UDID `C3415024-7575-481B-93EB-D1723775456F`）：
    - `testAnalysisDestinationHidesCustomTabBarOnConfirmAndConversation`
    - `testStockDetailAgentJourneyHidesTabBarAndReturnsFromFullShell`
    - `testAnalysisPipelineShowsFiveStepsAndDisablesComposerDuringRun`
    - `testStageOneWaitPipelineShowsWatchAndSkipDetails`
    - `testDetailEmptyBarsFailsWithoutDataQualityNoPlan`
    - `testEmptyBarsFailureKeepsFollowUpComposerDisabled`
    - 既有：`testStockDetailAgentEntrySkipsCodeInputAndReturnsToDetail`、`testCodeInputAgentSessionReturnsToCodeInputOnBackAndEdgeSwipe`、`testPaperAgentEntryAcceptsCodeAndShowsConfirmationThenConclusion`、`testPaperAgentConfirmationAppearsOnlyOnce`、`testAgentConversationExposesFollowUpChipsAndInput`、`testAgentCapsulesAreReachableOnRootTabsExceptSettings`、`testAgentConversationBasisDisclosureExpandsAndScrollsWideTableInsideContainer`
  - 定向单元：`FinanceAgentFollowUpCacheTests` + `FinanceAgentKlineRoutingContractTests`，`/tmp/finance-refresh-ticket03-impl-unit.xcresult` 通过。
  - 定向 UI 结果包：`/tmp/finance-refresh-ticket03-impl-ui.xcresult`（首轮部分超时后拆跑）、`/tmp/finance-refresh-ticket03-impl-ui-retry.xcresult`、`/tmp/finance-refresh-ticket03-impl-ui-basis.xcresult`，所列旅程均 Passed。
  - `git diff 30c7189 e03f26c -- Finance/Agent/Core Finance/DataSources Finance/Services` 为空。
  - 未改 `project.pbxproj`。用户 `Localizable.xcstrings` 原有工作区改动仍在，未还原。
  - 未标 resolved，未写正式 Answer。
- 2026-08-14 独立验收（`ticket_03_verify`，未改生产代码，不采信实现方自述，未复用 `/tmp/finance-refresh-ticket03-impl-*.xcresult`）：
  - HEAD `b02a304dbd8784c8646316979b9a3528accc2960`；实现 `e03f26c1da97b9ab2c850acb79716d0a6f6aada3` 是其祖先。
  - 设备：iPhone Air，iOS 26.5（osBuild 23F77），UDID `C3415024-7575-481B-93EB-D1723775456F`。
  - 核心 UI 6 条分三包重跑均 Passed：`/tmp/finance-refresh-ticket03-verify-tabs.xcresult`、`…-pipeline.xcresult`、`…-empty.xcresult`（另抽查代码入口返回）。
  - 定向单元 `/tmp/finance-refresh-ticket03-verify-unit.xcresult`：20/20 Passed。
  - 合计定向：**27 / 通过 27 / 失败 0 / 跳过 0**。
  - 覆盖 Tab Bar 隐藏、两种来源返回、五步管线、动态页头、分析中输入禁用、空数据不再出数据质量 No-Plan。
  - `git diff 30c7189 e03f26c -- Finance/Agent/Core Finance/DataSources Finance/Services` 为空。
  - 实现提交的 Localizable 只含本票 chrome key；用户 key `%@: %@ → %@` 与 `"0"` 仍在工作区。
  - 判定：**PASS**。

## Answer

分析目的页（确认态与对话态）在完整 `RootTabView` 壳层隐藏自定义 Tab Bar，代码输入与个股详情保留。页头使用真实股票与当前模型；五步卡片订阅既有 runner 进度；底部输入从首帧占位，基础分析完成前禁用。返回与系统侧滑仍走 `NavigationStack` 目的页。

实现 SHA：`e03f26c1da97b9ab2c850acb79716d0a6f6aada3`  
独立定向验收：PASS（核心 UI 6 + 返回抽查 + 单元 20，合计 27/27）

Map context: [map.md#ticket-03](../map.md#ticket-03)
