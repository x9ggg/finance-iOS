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

## Answer

实现提交 `df0a2b91d32bb56ab9f3c8eb862acb090b71b3bb` 完成本票。对话页用统一 No-Plan 卡标明数据质量 / 阶段一闸门 / 阶段二安全闸门，并同时给出机器码与中文解释。质量不合格路径在 `AgentAnalysisPipeline` 停住且不构造流式客户端；阶段一 wait/unknown 仍走 Core 既有短路（`callCount == 1`，无阶段二）；阶段二安全闸门否决记 `noPlanSource`。有阶段一诊断时照常展示。改写在 UI 层用 raw vs normalized diff 展示，未改 Core。模型「不下单」快乐路径仍点亮结论标。未做 09 折叠区与 10 追问 UI。

`/implement --effort 4`（通用正确性、编排/安全、测试/夹具、规格/范围；第五席作第二名通用评审）。本会话是子代理，无法再起 workflow/子评审；按四轴自审 0 open 后提交。

设备：iPhone 17 Pro，iOS 26.5（osBuild 23F77），UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`。全量默认 `Finance` scheme：`** TEST SUCCEEDED **`。结果包 `/tmp/finance-ticket08-full.xcresult`。`xcrun xcresulttool get test-results summary`：**总计 246 / 通过 243 / 跳过 3 / 失败 0 / 预期失败 0**，`result=Passed`。跳过项为既有三项：`testColdLaunchReportsInteractiveShellWithinOneSecond`、`testIPadUsesCenteredLimitedSingleColumnInLandscape`、`testLiveAshareTracerReachesNormalizedTencentSnapshot`。相对 07 独立验收基线 236 = +9 编排/呈现契约 +1 UI。
