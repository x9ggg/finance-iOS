# 09 — 分析依据折叠区

**What to build:** 想深究的用户能看到模型看到的全部东西：K 线数据表、逐棒几何特征表、结构辅助块、程序预填节点，以及阶段一与阶段二的两条决策轨迹。这些收在一个默认折叠的「分析依据」区里——不打开就不占地方，打开了每张表在自己的容器里横向滚动，页面本身永远不横向滚。逐棒几何有十六列，把它塞进一块 402 点宽的屏幕是本票的主要难点。

**Blocked by:** 06 — 曳光弹：模拟盘入口 → 代码输入 → 确认页 → 流式结论。

**Status:** resolved

**本票与 07、08、10 可并行。**

这是把「程序权威」从口号变成可核对事实的地方：用户能亲眼比对模型的说法与几何表的裁定。

- [x] 对话页默认只呈现管线步骤、结论与追问；表与轨迹全部收进折叠区
- [x] 折叠区包含：K 线数据表、逐棒几何特征表、结构辅助块、程序预填节点、阶段一决策轨迹、阶段二决策轨迹
- [x] 每张宽表在**自身容器内横向滚动**；页面本身不横向滚动
- [x] 数值沿用既有设计令牌的等宽数字与按位对齐
- [x] 行间使用发丝线分隔，密排，不用卡片
- [x] 涨跌方向的呈现经既有涨跌配色约定路由，并保留正负号——不只靠颜色
- [x] 决策轨迹显示节点编号、问题、裁定、依据与所引 K 线区间
- [x] 程序预填的节点与模型输出的节点在视觉上可区分
- [x] 折叠区在深浅两套外观下均可读
- [x] 折叠区内控件具备无障碍标签与稳定标识；宽表对辅助技术可导航
- [x] UI 旅程测试覆盖折叠区可展开、宽表在自身容器内滚动

## Comments

- 2026-08-14 主调度规划：本票不就地拆分。它是「程序权威可核对」的单一呈现切片——六块证据进默认折叠区。拆开会让 16 列宽表与折叠节奏失去一起验收的意义。07 入口、08 三来源卡、10 追问都不在本票。
- `/implement --effort 4`，4 名评审：
  1. 通用正确性：折叠区含 K 线表、逐棒几何、结构块、程序节点、阶段一/二轨迹；默认折叠；程序预填节点与模型节点可区分
  2. 窄屏布局：16 列几何表在**自身容器内**横向滚，页面本身永不横向滚；等宽数字 + 发丝线密排；涨跌走 `UpDownColor` 且保留正负号；深浅两套可读
  3. 测试/无障碍：UI 旅程覆盖展开 + 宽表自身滚动；稳定 identifier；宽表对辅助技术可导航；不新增接缝；禁止加长 `UITestMarketProvider`
  4. 规格与范围：不要把 Core ASCII 表当唯一 UI；不要做 10 追问芯片；不要重做 08 No-Plan；不要改 Core
- 实现方必须先读：`spec.md` 的 Out of Scope 与「决策沿革」、本票、`map.md`、02–08 的 Comments/Answer。随后读：`AgentConversationView.swift`（08 已有管线/流式/诊断/No-Plan/改写/结论标；折叠区加在这些之外，默认不要把表铺满屏幕）、`AgentNoPlanCard.swift`、`AnalysisSnapshot` / `asKlineFrame()`、`KlineTableRenderer`、`KlineFeatures.computeKlineGeometryFeatures`（16 列：序号/类型/实体比/上影比/下影比/收盘位置/Range/ATR/EMA关系/与前棒重叠/ii-iii/ioi/微双/缺口/EMA缺口数/近5突破/后续）、`MarketFeatures` 结构块、`DecisionNodes.programGateNodes`（`program_filled`）、`gate_trace`（阶段一/二决策轨迹：node_id / question / answer / reason / bar_range）、`DesignTypography.number`、`UpDownColor`、`AppHairlineDivider`、`FinanceLaunchUITests.swift`、`AgentUITestFixtures`。
- 对话页需要在分析结束后**留住 snapshot + outcome**，折叠区从这两份内存数据渲染。不要为了展示去改 Core，也不要再打一轮模型。
- 不要用 `KlineTableRenderer.render*` 的纯文本当唯一呈现——那是给模型看的 ASCII。界面要做成原生表：等宽数字、发丝线、容器内横向滚。
- 追问槽是 10 的活。默认「只呈现管线、结论与追问」里的追问此时可以空着；不要提前做芯片。
- 2026-08-14 实现交接：本票只做分析依据折叠区与 16 列原生宽表。未改 `Finance/DataSources/`、`Finance/Services/`、`Finance/Agent/Core/`，未加长 `UITestMarketProvider`。`project.pbxproj` 仅 4 行注册 `FinanceAgentBasisDisclosureTests.swift`。
  - 分析结束后对话页留住 `outcome.snapshot` + `AnalysisOutcome`，折叠区从内存 `AgentBasisDisclosure.make` 渲染，不再调模型。
  - 六块：`asKlineFrame()` K 线表、`computeKlineGeometryFeatures` 16 列、`computeSimpleMarketFeatures` 结构块、`programGateNodes`（`program_filled`）、`stage1.gate_trace`、`stage2.decision_trace`（空则回退 `gate_trace`）。不用 `KlineTableRenderer.render*` 当唯一 UI。
  - 宽表在自身 `ScrollView([.horizontal, .vertical])` + 页宽锁定，页面不横向滚。等宽 `DesignTypography.number`、发丝线、`UpDownColor` + 正负号。程序/模型徽章可区分。
  - 标识：`agent.basis.disclosure` / `.kline` / `.geometry` / `.structure` / `.program-nodes` / `.stage1-trace` / `.stage2-trace`。
  - 夹具只扩 `AgentUITestFixtures` 轨迹样例。UI：`testAgentConversationBasisDisclosureExpandsAndScrollsWideTableInsideContainer`。
  - 10：未做追问芯片/输入条，未开 `FreeChatSession`，未做结果缓存。确认键仍是 `finance.agent.outbound.confirmed`。08 No-Plan 语义未改。
- 2026-08-14 实现方全量（iPhone 17 Pro，iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）：构建 `/tmp/finance-ticket09-build.xcresult` `status=succeeded`；全量 `/tmp/finance-ticket09-full.xcresult` **总计 251 / 通过 248 / 跳过 3 / 失败 0**，`result=Passed`。相对 08 独立验收 246 = +4 呈现契约 +1 UI。
- 2026-08-14 独立验收第二轮（另一会话，未改生产代码，不采信实现方自述数字；未动 10/11 未提交稿；上一轮因网络中断且 `/tmp/finance-ticket09-independent-full.xcresult` 无 `Info.plist`，本轮开跑前已删除该损坏包与旧独立构建包后重跑）：
  - HEAD `0b68132bc82c6fe9534c3e519bac17651516a19a`（票据）≠ 08 基线 `0c5592d`。实现提交 `545ae7b4c5953ef66ea78ba4f961dcabd63265dc` 是 HEAD 祖先。工作区相对 HEAD 仅 `10-followups-caching-and-budget.md` / `11-docs-gates-and-final-acceptance.md` 已有未提交修改；无未跟踪生产文件。
  - 设备：iPhone 17 Pro，iOS 26.5（osBuild 23F77），UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`。未使用 iPad。
  - 独立 Debug 构建：`** BUILD SUCCEEDED **`，`status=succeeded`，0 error。结果包 `/tmp/finance-ticket09-independent-build.xcresult`（含 `Info.plist`）。
  - 独立全量默认 `Finance` scheme 测试：`** TEST SUCCEEDED **`。结果包 `/tmp/finance-ticket09-independent-full.xcresult`（含 `Info.plist`，非实现方 `/tmp/finance-ticket09-full.xcresult`）。`xcrun xcresulttool get test-results summary`：**总计 251 / 通过 248 / 跳过 3 / 失败 0 / 预期失败 0**，`result=Passed`。跳过项为既有三项：`testColdLaunchReportsInteractiveShellWithinOneSecond`、`testIPadUsesCenteredLimitedSingleColumnInLandscape`、`testLiveAshareTracerReachesNormalizedTencentSnapshot`。本票新增四条契约 + 一条 UI 均 Passed：`testDisclosureBuildsNativeSixteenColumnGeometryAndSignedChange` / `testStage2FallsBackToGateTraceWhenDecisionTraceIsEmpty` / `testSignedNumberKeepsPlusAndMinus` / `testUIFixtureSnapshotProducesWideGeometryRows` / `testAgentConversationBasisDisclosureExpandsAndScrollsWideTableInsideContainer`。相对 08 独立验收 246 = +4 呈现契约 +1 UI。
  - `Scripts/verify_finance_agent_core_port.sh` EXIT 0（32 个 Core Swift + 两套 prompts）。`Scripts/validate_project_identity.sh` PASS。
  - `git diff 0c5592d -- Finance/DataSources Finance/Services Finance/Agent/Core Finance/DataSources/UITestMarketProvider.swift` 皆空（比到工作区，`HEAD ≠ 0c5592d`）。`UITestMarketProvider.swift` blob 与 `0c5592d` 相同（`a7d0959de3893a8d37fe7897507a2ceec039406c`）。
  - `project.pbxproj` 相对 `0c5592d` 仅 +4 行：注册 `FinanceAgentBasisDisclosureTests.swift`（`FA0909…` 的 PBXBuildFile / PBXFileReference / group / Sources）。`objectVersion = 55`，`compatibilityVersion = "Xcode 13.0"`，无 objectVersion 55→70、无约 543 行重排。
  - 判定：**PASS**。

  逐条核对（落地物，非自述）：
  - 默认只呈现管线/结论，表与轨迹进折叠区：`AgentConversationView` `@State private var basisExpanded = false`，`startAnalysis` / `applyCancellation` 复位 false。折叠头 `agent.basis.disclosure` 在管线之后；`if isExpanded` 才渲染六块。UI：`testAgentConversationBasisDisclosureExpandsAndScrollsWideTableInsideContainer` 断言展开前 `agent.basis.geometry` 不存在。
  - 六块证据：`AgentBasisDisclosure.make` → `klineTable(snapshot.asKlineFrame())` / `geometryTable`←`KlineFeatures.computeKlineGeometryFeatures`（16 列 id 与 `geometryColumnIDs` 一致）/ `structureRows(MarketFeatures.computeSimpleMarketFeatures)` / `DecisionNodes.programGateNodes` / `stage1.gate_trace` / `stage2.decision_trace`（空则回退 `gate_trace`，`testStage2FallsBackToGateTraceWhenDecisionTraceIsEmpty`）。视图标识：`agent.basis.kline` / `.geometry` / `.structure` / `.program-nodes` / `.stage1-trace` / `.stage2-trace`。UI 展开后逐个 `waitForExistence`。
  - 宽表自身横向滚、页面不横向滚：`AgentBasisWideTable` 为 `ScrollView([.horizontal, .vertical])`，视口 `.frame(width: contentWidth)`；对话页 `ScrollView` 纵向 + `VStack.frame(width: pageWidth)`。UI 断言 `page.frame.width == windowWidth`，对 geometry `swipeLeft` 后页宽与 `disclosure.frame.minX` 不变，且 `agent.basis.geometry.col.seq` 的 `minX` 变小。
  - 等宽数字 + 按位对齐：单元格 `DesignTypography.number`；数值列 `alignment: .trailing`（`yangYin` 标 `numeric: false`，不按数值对齐）。
  - 发丝线密排、无卡片：行间 `AppHairlineDivider()`，无卡片容器。
  - 涨跌经 `UpDownColor.for_` 且保留正负号：`signedColor` → `UpDownColor.for_`；`AgentBasisDisclosure.signedNumber` / `signedPercent`；涨跌幅单元格要求含 `+`/`-` 且以 `%` 结尾。`testSignedNumberKeepsPlusAndMinus`：`+1.25` / `-1.25` / `+0.50%` / `-0.50%`。
  - 决策轨迹五字段：`AgentBasisTraceRow` 渲染 `nodeId` / `question` / `answer` / `reason` / `barRange`；无障碍文案「节点/问题/裁定/依据/区间」。契约断言 program 节点三字段非空且 `barRange` 非空。
  - 程序/模型可区分：`isProgramFilled`（JSON `program_filled`）→ 徽章「程序」/`DesignTokens.acc` vs 「模型」/`fg2`。`programGateNodes` 全部 `program_filled: true`；阶段一夹具节点 `[false, true]`。
  - 深浅两套：颜色只走 `DesignTokens` 动态 `UIColor` + `UpDownColor`，视图不自行分支外观。
  - 无障碍与稳定标识：折叠钮 `accessibilityIdentifier("agent.basis.disclosure")` + label/value/hint；表 `identifier.col.<id>` / `identifier.row.<index>`；轨迹 `sectionIdentifier.node.<nodeId>`；行 `accessibilityElement(children: .ignore)` + 组合 label。
  - UI 旅程：`testAgentConversationBasisDisclosureExpandsAndScrollsWideTableInsideContainer`（本轮 Passed，36.5s）。
  - 分析结束后留内存：`apply(outcome:)` 写 `retainedSnapshot` / `retainedOutcome` / `basisModel = AgentBasisDisclosure.make(...)`，不再调模型、不改 Core。
  - 原生表不是 ASCII 唯一呈现：`AgentBasisDisclosure` / `AgentBasisDisclosureView` 零引用 `KlineTableRenderer`；UI 是 `LazyVStack`+`HStack` 单元格，不是 `render*` 纯文本。
  - 08 No-Plan 未改：`AgentNoPlanCard.swift` / `AgentNoPlanPresentation.swift` 相对 `0c5592d` 空 diff。`apply(outcome:)` 仍先 `card(outcome:)` 再结论标。`testDetailAgentNoPlanCardShowsDataQualitySource` 本轮 Passed。
  - 10 未做：Views 零引用 `FreeChatSession` / `AgentFollowUpSupport`；无追问芯片/输入条/结果缓存；无 `conversationOver`。确认键仍是 `AgentOutboundConfirmationStore.defaultsKey = "finance.agent.outbound.confirmed"`。夹具只给 `AgentUITestFixtures` 快乐路径补了 `gate_trace`/`decision_trace` 样例，未加长 `UITestMarketProvider`（universe 仍 `000001`/`00700`/`AAPL`，日 K 仍 `min(count, 30)`）。

  硬约束：
  1. `Finance/DataSources/`、`Finance/Services/`、`Finance/Agent/Core/` 相对 `0c5592d` 零 diff。
  2. `UITestMarketProvider` 相对 `0c5592d` 零改动。
  3. `project.pbxproj` 仅 4 行测试注册，无 objectVersion 升级或大重排。
  4. 不用 Core ASCII 表当唯一 UI。
  5. 不做 10 追问芯片/输入条/`FreeChatSession`/结果缓存。
  6. 不重做 08 No-Plan 语义。
  7. 不改 Core；`verify_finance_agent_core_port.sh` 通过。
- 2026-08-14 主调度把关：HEAD `0b68132` ≠ `0c5592d`；独立全量包数字与验收方一致；禁改目录 / 夹具日 K 无 diff；pbxproj 仅 4 行测试注册；抽查折叠区与 16 列宽表后收口。

## Answer

实现提交 `545ae7b4c5953ef66ea78ba4f961dcabd63265dc` 完成本票。对话页在分析结束后留住 `AnalysisSnapshot` + `AnalysisOutcome`，默认折叠的「分析依据」从内存渲染六块原生证据：K 线表、16 列逐棒几何、结构辅助块、程序预填节点、阶段一 `gate_trace`、阶段二 `decision_trace`。宽表在自身容器内横向滚动，页面不横向滚。数值走 `DesignTypography.number`，行间发丝线，涨跌经 `UpDownColor` 并保留正负号。程序预填与模型节点用 `program_filled` 徽章区分。未改 Core / 数据层 / `UITestMarketProvider`，未做 10 追问，未重做 08。

`/implement --effort 4`（通用正确性、窄屏布局、测试/无障碍、规格/范围；skill 第五席作第二名通用评审）。本会话是子代理，无法再起 workflow/子评审；按四轴自审 0 open 后提交。首轮修了 body 内重复计算几何、跨区重复 node identifier、阳阴列误当数值对齐。

实现方设备 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）。构建 `/tmp/finance-ticket09-build.xcresult` 为 `status=succeeded`、0 error。全量 `/tmp/finance-ticket09-full.xcresult`：总计 251 / 通过 248 / 跳过 3 / 失败 0。

独立验收第一轮因网络中断失败，损坏包已弃。第二轮由另一全新会话在同一设备重跑。主调度直接重读结果包：构建 `/tmp/finance-ticket09-independent-build.xcresult` 为 `status=succeeded`、0 error；全量 `/tmp/finance-ticket09-independent-full.xcresult` 为总计 251、通过 248、跳过 3、失败 0、预期失败 0，`result=Passed`，设备与 UDID 一致。`Scripts/validate_project_identity.sh` 通过；`Scripts/verify_finance_agent_core_port.sh` 通过；`git rev-parse --short HEAD` = `0b68132` ≠ 08 基线 `0c5592d`；`git diff 0c5592d -- Finance/DataSources Finance/Services Finance/Agent/Core` 为空；`project.pbxproj` 仅 4 行测试注册，无 objectVersion 升级。抽查默认折叠、16 列几何、宽表自身横向滚、程序/模型徽章，均与验收项一致。相对 08 验收基线 246 = +4 呈现契约 +1 UI。
