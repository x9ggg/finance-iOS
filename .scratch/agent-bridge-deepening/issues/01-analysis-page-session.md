# 01 — 分析页会话：运行编排收进 Bridge

**What to build:** 对话页不再持有运行编排状态。Bridge 层新增一个可观察的分析页会话对象：进入页面创建、离开即弃，暴露 start / retry / sendFollowUp / cancel 四个动作与只读状态（进度、结论、流式标志、分析依据、追问轮次）；数据与模型客户端闭包仅在构造时注入。世代与取消纪律只有一套机制（运行会话 actor 内），View 只做呈现。阶段二原始 JSON 完全留在 Bridge 内部。现有运行器的多参数签名退役，合同测试全部改走会话接口；验收测试不再读取 View 源码文本，改断言会话行为。

**Blocked by:** None — can start immediately.

**Status:** resolved

- [x] 会话对象落地：四个动作 + 只读状态，构造注入，View 的运行类 @State 全部移除
- [x] 12 参数运行器签名退役，编排体吸收进会话；合同测试 7 处调用迁移到会话接口，全部绿
- [x] View 侧世代计数与页面任务生命周期类型删除，世代/取消纪律统一在 actor 内
- [x] 阶段二原始 JSON 不再出现在 View 层，改写对比所需数据由 Bridge 内部持有
- [x] 新增会话单测：start→retry→followUp→cancel 序列、陈旧回调不落地、设置恢复路径
- [x] 验收测试中读取 View 源码文本的断言改写为等价会话行为断言，覆盖不降
- [x] 现有全部测试套件绿（含黄金对拍、UI 测试）

## Comments

**2026-08-22 实施记录（agent）**

- 新增 `Finance/Agent/Bridge/AgentAnalysisPageSession.swift`（`@Observable`，主线程）：构造注入 `Dependencies`（load / makeClient / coreSettings / providerKind / hasCredential / followUpSessionFactory / traceDirectory 闭包，仅构造时传入）；动作 = `start` / `retry(at:)` / `retry(followUpTurn:)` / `sendFollowUp` / `cancel`（+ `pageDismissed`、`beginSettingsRecovery`、`finishSettingsRecovery`）；只读状态 = 进度、progressTimeline、确定性摘要、结论卡、No-Plan、诊断、改写、分析依据、outcome、追问轮次/流式/横截面提示/已问建议。
- `AgentAnalysisRunner`（12 参数）与 `AgentAnalysisPageTaskLifecycle` 删除；编排体（含 ProgressBox、seal）逐字吸收进会话文件。`AgentAnalysisRunSession` actor 重塑为 Visit 纪律唯一属主（世代 + 令牌 + 任务；base / followUp 两个 Slot，`endPage` 拒绝在场访问但允许再次进入页面后开启新访问）。
- View（AgentConversationView）只剩 4 个 @State：会话句柄 + basisExpanded / followUpDraft / showsAgentSettings 纯 UI 状态；阶段二原始 JSON 仅存于会话私有 `stage2RawResponse`。
- 测试迁移：`FinanceAgentFollowUpCacheTests`（原 8 处运行器调用：直调 7 处 + helper）与 `FinanceAgentKlineRoutingContractTests`（3 处 + helper）全部改走会话接口；`testStaleGenerationCannotWriteBackToSession` 与两个 page-disappearance 测试由新会话测试取代（陈旧访问写入被拒 + 取消后迟到回调被拒 + 取消纪律在 actor）。验收测试：会话行为断言新增于 `FinanceAgentAnalysisPageSessionTests`（含「阶段二 JSON 不外泄、仅活性标志 + 结构化结论」）；对话页源码断言改为 (a) 注入 locale 的质量诊断本地化行为测试、(b) chrome/可达性标识登记入既有 `testAgentControlsExposeStableAccessibilityIdentifiers` 门（纯 chrome 标记，行为已由会话测试与 UI 测试覆盖）。
- 评审（/code-review 两轴）后修复：`endPage` 永久闩锁导致同 security 重进页面白屏（改为可重入访问）；重试/设置恢复重启时 basisExpanded / followUpDraft 的复位回到 View；`finishSettingsRecovery` 返回动作供 View 复位；actor 双槽重复形状合并为 `Slot`；`Dependencies` 冗余显式 init 与 `dispatchFollowUp` 重复守卫删除。
- 已知偏差（记录在案）：运行器调用点实为 11 处（票面写 7），全部迁移；`progressTimeline`（进度过往值）与 `outcome`（追问 grounding 所需）作为额外只读状态暴露——前者使原 onProgress 收集器断言可确定性迁移。
- 测试证据：FinanceTests 302/302 绿（含黄金对拍与 FinalAcceptance/架构门）。FinanceUITests 54 例：分析与追问全链路（管线、结论、No-Plan、追问气泡/重试/设置恢复、basis 披露、可达性）在修复后构建上全绿；`testFollowUpJourneySendsFreeTextAndSuggestionSerially` 曾在全量跑中抖动一次、单独与后续重跑均绿（测试源码自带 iOS 26.5 timing workaround 注释）。`testThreeMarketSearchAddRefreshDetailAndDeleteJourney` 因模拟器内实时美股搜索持续失败（主机直连 Yahoo 正常、当日早些时候全量跑亦绿），已在改动前提交 33fb783 的工作树中以同样方式复现——与本票无关的环境故障，非回归。
