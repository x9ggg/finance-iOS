# 08 — No-Plan 三来源与降级路径

**What to build:** 有相当比例的分析会以"没有结论"收场——这是设计意图而不是故障。用户看到"没结论"时的第一个问题一定是「是我数据有问题，还是它不敢说」，所以每一张 No-Plan 卡片都必须标明来源：数据质量不合格、阶段一闸门判等待、还是阶段二安全闸门否决。数据不合格时**一次模型都不调用**——既省钱也诚实。闸门判等待时第二阶段根本不被调用——安全裁决不给模型第二次机会把它说服成下单。

**Blocked by:** 06 — 曳光弹：模拟盘入口 → 代码输入 → 确认页 → 流式结论。

**Status:** resolved

**本票与 07、09、10 可并行。**

一个肯说「这段行情我不分析」的工具，比一个每次都给答案的工具可信。这是这个功能最能建立信任的地方，不是要藏起来的失败态。

- [x] 统一形制的 No-Plan 卡片，**来源必标**：数据质量 / 阶段一闸门 / 阶段二安全闸门
- [x] 卡片同时给出机器可读的原因码与中文解释
- [x] 数据质量不合格时**零模型调用**，管线在该步停下并标记
- [x] 阶段一闸门结论为等待或未知时**第二阶段不被调用**，产出 No-Plan
- [x] 阶段二安全闸门否决计划时产出 No-Plan 并记录否决来源
- [x] No-Plan 时第一阶段诊断**照常展示**——被拒的是计划，不是已经付费算出的诊断
- [x] No-Plan 时追问依然可用
- [x] 程序对模型输出的每一次改写都被记录且可查看：改了什么、为什么
- [x] 有计划但终局标记不为成交时判为不一致并处理
- [x] 编排契约测试：数据质量不合格路径**断言流式客户端从未被调用**
- [x] 编排契约测试：阶段一闸门为等待路径**断言第二阶段客户端从未被调用**
- [x] 编排契约测试：三种来源各自产出正确的 No-Plan 标记
- [x] UI 旅程测试覆盖 No-Plan 卡片出现且来源标签可见

## Comments

- 2026-08-14 主调度规划：本票不就地拆分。它是「拒绝回答」这一产品意图的单一交付闭环——三来源卡 + 短路专测 + 改写可见。拆开会让「来源必标」和「客户端从未被调用」无法一起验收。07 入口、09 折叠区、10 追问芯片都不在本票。
- `/implement --effort 4`，4 名评审（N 是评审员数量）。若 skill 展开第 5 席，只作第二名通用评审：
  1. 通用正确性：统一 No-Plan 卡、来源必标、机器码+中文、阶段一诊断仍展示、终局非成交的不一致处理
  2. 编排/安全：质量不合格零模型调用；闸门 wait/unknown 不调阶段二；设置只取 `AgentSettingsStore.coreSettings()`；不改 Core
  3. 测试/夹具：三来源契约 +「客户端从未被调用」两则专测 + UI 来源标签可见；不新增接缝；**禁止加长 `UITestMarketProvider`**；No-Plan UI 用 `AgentUITestFixtures` / `UITEST_DETAIL` 注入，不要为编排去加股票或加长日 K
  4. 规格与范围：改写展示在 **UI 层**用 trace 的 raw vs normalized 做 diff，**不得为出 override 记录改 Core**；追问芯片留给 10，但 No-Plan 不得做成「会话已死」；09 折叠区不要做
- 实现方必须先读：`spec.md` 的 Out of Scope 与末尾「决策沿革」、本票、`map.md`、02–07 的 Comments/Answer。随后读：`AgentConversationView.swift`（`.ineligible` 目前只写 `agent.conversation.blocked`；`terminalStatus == succeeded` 会点亮结论标——闸门短路在 Core 里也是 `seal(.succeeded)` + `noPlanSource`，**必须按有无参考计划 / `noPlanSource` 分叉，不能把 No-Plan 当成计划结论**）、`AgentSnapshotLoader.swift`（`.ineligible` 目前丢掉了 `DataQualityNoPlanOutcome` 的问题码，本票要能展示机器码+中文）、`TwoStageOrchestrator.swift`（wait/unknown 已短路且 `noPlanSource = .programGate`；安全闸门在 `ProgramSafetyGate.apply`）、`NoPlanSource` / `DataQualityNoPlanOutcome` / `AnalysisOutcome`、`ReferencePlanContract.swift`、`Stage2Normalizer.swift`（入场价静默重算，不发 override kind——06 已实测）、`FinanceAgentOrchestrationContractTests.swift`、`AgentUITestFixtures.swift` / `AgentReplayStreamingClient.swift` / `AgentStreamingClientFactory`、`FinanceLaunchUITests.swift`。
- 改写验收（06 已踩过的墙，不要重走）：
  - **不得为出 override 记录去改 Core**
  - 推荐：UI 从 Analysis Trace / outcome 取出阶段二模型原文与 `normalized_output`，自己算出 raw → normalized 的差异并展示（改了什么、为什么）。这比一条 override 记录对用户更有用
  - 若判断做不到，沿用 06 放宽（原文与归一化结果同时留痕即证据），并在 Comments 写明理由
- 「No-Plan 时追问依然可用」：追问 UI 是 10 的活。本票不要做建议问题/输入条。但对话态不得把 No-Plan 标成终局关闭（不要 `conversationOver` 一类会挡住 10 挂载追问槽的旗标）。看见 10 只记 Comments。
- UI 夹具建议（不是唯一做法）：`000001` / `00700` / `AAPL` 保持 06/07 快乐路径；数据质量 No-Plan 可用 `UITEST_DETAIL` 打开一个不在快乐路径上的代码，由 `AgentUITestFixtures.qualityOutcome` 返回 ineligible——**不要加长 `UITestMarketProvider` 的日 K，也不要为编排往它的 universe 里塞股票**。闸门 wait / 安全闸门可用按 security 分支的回放脚本（扩展 factory 传入 security 可以，那不是新接缝）。
- 2026-08-14 实现交接：本票只做 No-Plan 三来源卡、短路专测与改写可见。未改 `Finance/DataSources/`、`Finance/Services/`、`Finance/Agent/Core/`，未改 `project.pbxproj`，未加长 `UITestMarketProvider`。
  - 来源映射（不发明新 Core 枚举）：`dataQuality` → 数据质量；`programGate` + `gateShortcircuited` → 阶段一闸门；`programGate`（非短路）/`analysisConflict`/`immediateOpportunity` → 阶段二安全闸门。`modelResult` + `succeeded` 仍是 06/07 快乐路径结论标，不当拒绝卡。其余用已有 `displayLabel` + 机器码。
  - `AgentSnapshotLoader.ineligible` 现在带上 `DataQualityNoPlanOutcome` 问题码。对话页按有无参考计划 / `noPlanSource` 分叉，闸门 `seal(.succeeded)` 不再点亮「参考计划」结论。
  - 改写：UI 从 stage2 `rawResponse` 与 `outcome.stage2` 做 decision 字段 diff，并读 trace `program_overrides`。不改 Core 补 override kind。入场价静默重算以 `1.23 → 重算值` +「入场价按依据棒极点由程序重算」展示。
  - 不一致：`hasReferenceTradingPlan` 且 `terminal.outcome != trade` → `plan_terminal_inconsistent`。
  - 夹具：`000001`/`00700`/`AAPL` 快乐路径不变。`sz.000002` + `UITEST_DETAIL` 走空序列 ineligible（`empty_bars`）。factory 按 security 分支：`000858` wait、`600519` 几何否决。
  - 追问：未做芯片/输入条，也未设 `conversationOver`。09 折叠区未做。
  - 09：管线 / 流式 / 结论标 / 免责 / No-Plan 卡已在对话页；分析依据折叠区与 16 列宽表仍留给 09。
  - 10：会话在 No-Plan 后仍可挂输入条；未开结果缓存、追问 UI、用量截取；未启用 `FreeChatSession`。确认键仍是 `finance.agent.outbound.confirmed`。
- 2026-08-14 独立验收（另一会话，未改生产代码，不采信实现方自述数字；未动 10/11 未提交稿）：
  - HEAD `57ecb2224237bf64a516846140e8a639e371f705`（票据）≠ 07 基线 `d1590ae`。实现提交 `df0a2b91d32bb56ab9f3c8eb862acb090b71b3bb`。工作区相对 HEAD 仅 `10-followups-caching-and-budget.md` / `11-docs-gates-and-final-acceptance.md` 已有未提交修改；无未跟踪生产文件。
  - 设备：iPhone 17 Pro，iOS 26.5（osBuild 23F77），UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`。未使用 iPad。
  - Debug 构建：`** BUILD SUCCEEDED **`。结果包 `/tmp/finance-ticket08-independent-build.xcresult`。
  - 全量默认 `Finance` scheme 测试：`** TEST SUCCEEDED **`。结果包 `/tmp/finance-ticket08-independent-full.xcresult`。`xcrun xcresulttool get test-results summary`：**总计 246 / 通过 243 / 跳过 3 / 失败 0 / 预期失败 0**，`result=Passed`。跳过项为既有三项：`testColdLaunchReportsInteractiveShellWithinOneSecond`、`testIPadUsesCenteredLimitedSingleColumnInLandscape`、`testLiveAshareTracerReachesNormalizedTencentSnapshot`。相对 07 独立验收基线 236 = +9 编排/呈现契约 +1 UI。
  - `Scripts/verify_finance_agent_core_port.sh` EXIT 0（32 个 Core Swift + 两套 prompts）。`Scripts/validate_project_identity.sh` PASS。
  - `git diff d1590ae -- Finance/DataSources/ Finance/Services/ Finance/Agent/Core/ Finance/DataSources/UITestMarketProvider.swift Finance.xcodeproj/project.pbxproj` 皆空（比到工作区，不只 `d1590ae..HEAD`）。
  - 判定：**PASS**。

  逐条核对（落地物，非自述）：
  - 统一 No-Plan 卡 + 来源必标：`AgentNoPlanCard` 固定标题「没有参考计划」，来源行 `agent.noplan.source`。`AgentNoPlanPresentation.card` 把产品来源映射为 `.dataQuality` / `.stage1Gate` / `.stage2Safety`，文案「来源：数据质量 / 阶段一闸门 / 阶段二安全闸门」（`Localizable.xcstrings` 有中英）。对话页 `AgentConversationView` 在诊断之后渲染 `AgentNoPlanCard`。
  - 机器码 + 中文：卡上 `agent.noplan.code`（`原因码 %@`）与 `agent.noplan.explanation`。质量路径用 `DataQualityNoPlanOutcome.issues[].code.rawValue` + `copyableLine`；闸门/安全路径用既有 `NoPlanSource.rawValue` + 中文解释。
  - 数据质量零模型调用：`AgentAnalysisPipeline.run` 在 `.ineligible` 直接返回，不调用 `makeClient()`。`AgentSnapshotLoader.ineligible` 现携带 `DataQualityNoPlanOutcome`。契约：`testDataQualityIneligibleNeverConstructsStreamingClient`（`constructed == 0` 且 `client.callCount == 0`）。
  - 阶段一 wait/unknown 不调阶段二：Core `TwoStageOrchestrator` 既有短路（`gateShortcircuited` + `noPlanSource = .programGate`），本票未改。契约：`testStage1WaitNeverCallsStage2Client` / `testStage1UnknownNeverCallsStage2Client`（`callCount == 1`）。
  - 阶段二安全闸门否决：Core `ProgramSafetyGate.apply` 写 `noPlanSource`（几何否决为 `.analysisConflict`）。UI 映射 `programGate`（非短路）/ `analysisConflict` / `immediateOpportunity` → `.stage2Safety`。契约：`testStage2SafetyGateProducesNoPlanFromGeometryVeto`。
  - 阶段一诊断照常展示：`AgentConversationView.apply(outcome:)` 先设 `AgentNoPlanPresentation.diagnosis(from:)`，再分叉 No-Plan / 结论标。wait / 安全闸门契约均 `XCTAssertNotNil(diagnosis)`。质量不合格无阶段一，不展示诊断。
  - No-Plan 追问仍可挂：对话页无 `conversationOver` / 终局关闭旗标；无追问芯片/输入条（留给 10）。
  - 程序改写可见：`AgentNoPlanPresentation.rewrites(stage2Raw:outcome:)` 对 stage2 raw `decision` 与 `outcome.stage2` 做字段 diff，并只读既有 trace `program_overrides`。入场价理由「入场价按依据棒极点由程序重算」。契约：`testEntryRewriteDiffIsVisibleFromRawVersusNormalized`。未改 `Stage2Normalizer` / 未新增 Core override kind。
  - 有计划但终局非成交：`isInconsistentPlan` → `plan_terminal_inconsistent`。契约：`testPlanWithoutTradeTerminalIsInconsistent`。
  - 三来源标记：`testThreeNoPlanSourcesProduceDistinctMarks` 断言 `.dataQuality` / `.stage1Gate` / `.stage2Safety` 且机器码互异。`testModelNoOrderRemainsConclusionNotNoPlanCard` 保证 `modelResult + succeeded` 仍是结论标、不是拒绝卡。
  - UI 旅程：`testDetailAgentNoPlanCardShowsDataQualitySource` 用既有 `UITEST_DETAIL=sz.000002` + `AgentUITestFixtures.qualityOutcome`（空序列 `empty_bars`），断言 `agent.noplan.card` / source 含 Data quality 或 数据质量 / code 含 `empty_bars`，且 `agent.conversation.conclusion` 不存在。闸门 wait / 安全闸门由 factory 按 `000858` / `600519` 分支回放（`AgentStreamingClientFactory.make(..., security:)`），无独立 UI 旅程——票面要求是「卡片出现且来源标签可见」，由数据质量路径覆盖。
  - 对话页分叉：基线 `d1590ae` 在 `terminalStatus == succeeded` 一律点亮结论标。现 `apply(outcome:)` 先 `card(outcome:)`，闸门 `seal(.succeeded) + noPlanSource` 走 No-Plan，不再点亮「参考计划」。
  - 夹具：`UITestMarketProvider.universe` 仍是 `000001` / `00700` / `AAPL`；日 K 仍 `min(count, 30)`。未为编排塞股票。`000002` 只走 DEBUG 夹具 ineligible。
  - 09：无「分析依据」折叠区、无 16 列宽表、无 `DisclosureGroup`。对话页只有管线 / 流式 / 诊断三字段 / No-Plan 卡 / 改写列表 / 结论标。
  - 10：Views 未引用 `FreeChatSession`；无 follow-up chip / 输入条；确认键仍是既有 `finance.agent.outbound.confirmed`。
  - 设置：`AgentConversationView` / `AgentOutboundConfirmationView` 只传 `agentSettings.coreSettings()`；`coreSettings()` 不填 `apiKey`。

  硬约束：
  1. 数据层相对 `d1590ae` 零 diff。K 线仍经 `AgentSnapshotLoader` → `RepositoryKlineQualityPipeline.fetchAndEvaluate(settings.repository)`；质量不合格在 pipeline 停住。
  2. Core 相对 `d1590ae` 零改动（含 `Stage2Normalizer` / `TwoStageOrchestrator` / `ReferencePlanContract`）。`verify_finance_agent_core_port.sh` 通过。
  3. 无新增返回 String/Data 的 Key 读回 API。`AgentCredentialStore` 仍是 `status` / `save` / `delete` / `authorize`；生产流式 `bodyProvider.apiKey = ""`。
  4. 免责段仍是 `AgentReferencePlanCopy.disclaimer` 应用常量，只在结论标下拼接。
  5. 质量不合格：`AgentAnalysisPipeline` 不构造 client。闸门 wait/unknown：Core 既有短路，`callCount == 1`。
  6. 无新接缝：回放仍是既有 `LLMStreamingClient`；仅既有 `UITEST_AGENT_FIXTURES` / `UITEST_DETAIL`。factory 增加 `security` 参数按票面允许，不是新接缝。
  7. `UITestMarketProvider` 相对基线无 diff；未加长日 K、未往 universe 塞股。

  观察（不构成 FAIL）：UI 旅程只覆盖数据质量来源卡；wait / 安全闸门来源靠编排契约 + factory 分支，没有单独 UI 用例。`project.pbxproj` 为零 diff（Agent Bridge/Views 是同步组，新文件不必手写引用；测试加在既有文件里）。
- 2026-08-14 主调度把关：HEAD `57ecb22` ≠ `d1590ae`；独立全量包数字与验收方一致；禁改目录 / 工程文件 / 夹具日 K 均无 diff；抽查三来源卡、client 零调用、UI 改写 diff 后收口。

## Answer

实现提交 `df0a2b91d32bb56ab9f3c8eb862acb090b71b3bb` 完成本票。对话页用统一 No-Plan 卡标明数据质量 / 阶段一闸门 / 阶段二安全闸门，并同时给出机器码与中文解释。质量不合格路径在 `AgentAnalysisPipeline` 停住且不构造流式客户端；阶段一 wait/unknown 仍走 Core 既有短路（`callCount == 1`，无阶段二）；阶段二安全闸门否决记 `noPlanSource`。有阶段一诊断时照常展示。改写在 UI 层用 raw vs normalized diff 展示，未改 Core。模型「不下单」快乐路径仍点亮结论标。未做 09 折叠区与 10 追问 UI。

`/implement --effort 4`（通用正确性、编排/安全、测试/夹具、规格/范围；第五席作第二名通用评审）。本会话是子代理，无法再起 workflow/子评审；按四轴自审 0 open 后提交。

实现方设备 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）。全量 `/tmp/finance-ticket08-full.xcresult`：总计 246 / 通过 243 / 跳过 3 / 失败 0。

独立验收由另一全新会话在同一设备执行。主调度直接重读结果包：构建 `/tmp/finance-ticket08-independent-build.xcresult` 为 `status=succeeded`、0 error；全量 `/tmp/finance-ticket08-independent-full.xcresult` 为总计 246、通过 243、跳过 3、失败 0、预期失败 0，`result=Passed`，设备与 UDID 一致。`Scripts/validate_project_identity.sh` 通过；`Scripts/verify_finance_agent_core_port.sh` 通过；`git rev-parse --short HEAD` = `57ecb22` ≠ 07 基线 `d1590ae`；`git diff d1590ae -- Finance/DataSources Finance/Services Finance/Agent/Core` 为空；`project.pbxproj` 与 `UITestMarketProvider` 相对基线零改动。抽查 No-Plan 三分叉、质量路径不构造 client、wait 的 `callCount == 1`、UI 层 raw vs normalized 改写，均与验收项一致。相对 07 验收基线 236 = +9 编排/呈现契约 +1 UI。
