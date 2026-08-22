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

**2026-08-22 修复实施记录（agent，/code-review 两轴拦截后）**

提交 0f9b5df 把一次失败的 `git stash pop` 冲突现场原样提交（三个生产文件共 21 处冲突块、双 `transcript` 定义、双取消设计并存，无法编译）。本次一致选取评审后修复（Stashed）一侧解决全部冲突，并关闭两轴评审的其余发现：

- 冲突解决（Session/RunState/ConversationView 三文件）：`Slot` 化 actor（可重入访问、非可选 `begin*Visit` 返回）、`finishSettingsRecovery` 返回 `AgentSettingsRecoveryAction`、`Dependencies` 冗余 init 与 `dispatchFollowUp` 重复守卫删除、View 重试/设置恢复重启时复位 `basisExpanded`/`followUpDraft`；删除重复的上游侧 `transcript` 及其残尾。
- 「离开即弃」落实：View `onDisappear` 改为 `cancel()` 后置空会话句柄，重进页面构建新会话（进入即创建、离开即弃的字面语义）；`pageDismissed()`（`cancel()` 的纯转发 Middle Man）删除，动作面收敛回票面四动作 + 设置恢复对。
- `progressTimeline`（生产无读者、纯测试状态）删除：进度「经 in-flight 到 completed」改由门控采样断言——load 闭包门控处采样 dailyKline in flight，GatedStreamingClient 阶段一/二入口门控处采样对应步骤 in flight；陈旧访问测试的 timeline 断言改为 `activeFailure == nil` 等价断言；FollowUpCache 镜像 fixture 保留五步完成断言。
- `terminalStatus?.rawValue == "cancelled"/"failed"` 字符串比较改为枚举 case 比较（`== .cancelled` / `== .failed`）。
- View 的 `session.progress.diagnostics.*` 链式访问收敛到会话投影 `session.diagnostics`。
- 验收测试不再读取对话页 View 源码文本：`FinalAcceptanceTests` 的 chrome 标记登记条目删除（page/conclusion/blocked/diagnosis/stream 标识已由 UI 测试运行时真实查询覆盖，行为已由会话测试覆盖）。
- 工作树 Localizable.xcstrings 的坏源码抽取产物（278 键 stale 标记 + 空 `'0'` 键）确认无真实翻译内容后恢复到 HEAD。
- 测试证据（修复后全量）：`./Scripts/validate_release_gates.sh` PASS；`xcodebuild build` SUCCEEDED；`xcodebuild test`（iPhone 17 Pro，UDID 0B36D03F）全绿——FinanceTests 302/302（含改写后的会话进度门控采样测试与黄金对拍），FinanceUITests 54 例执行、0 失败、3 例条件跳过（Release/iPad/opt-in 公网专项，与 ACCEPTANCE.md 记载一致）。

**2026-08-22 复审收口（agent，第二轮 /code-review 后）**


复审确认 6 项发现中 5 项关闭，对两项残留的处置：

- 覆盖缺口（删除源码门后 4 个 chrome 标记无人认领）→ 补运行时断言并记录映射：`agent.summary.quality-diagnostic` 在 sz.000019 部分本地旅程新增存在性 + 闭合根数断言（该旅程 12 根 < 模型下限 20 根，必然渲染继续分析披露块）；`.dynamicTypeSize(.xSmall ... .accessibility5)` 的可用性行为由既有 `testAgentAccessibilityTextSizeKeepsNoPlanAndBasisInsideWindow`（AccessibilityXXXL 启动、断言卡片不出窗）运行时覆盖；`agent.rewrite.list` 与结果卡由会话行为等价断言覆盖（`testStageTwoStreamIsALivenessFlagAndRawJSONStaysInsideTheSession` 断言改写内容、多个测试断言 `analysisResult` 内容）——即票面「改写为等价会话行为断言」的原文路径。
- `outcome` 保留可读（有意决策，非遗漏）：三个合同测试文件共 23 处读点（KlineRouting 合同经 `XCTUnwrap(session.outcome)` 断言封存结果、本地完成路径以 `outcome == nil` 判别、追问 grounding 断言 `noPlanSource`/`runID`）；改为私有会迫使这些断言改走投影间接推断，与「覆盖不降」冲突。生产侧 View 不读它（已验证），内部 grounding 用途不受可见性影响。
**2026-08-23 复审修复与偏差补记（agent，第三轮 /code-review 后）**

标准轴修复（等价变换）：

- `Dependencies.live` 工厂落进 Bridge（承 `AgentFollowUpSessionFactory.live` 先例）：View 不再点名 `AgentSnapshotLoader.load` / `AgentStreamingClientFactory.make`，只把两个环境对象（`AppSettings` / `AgentSettingsStore`）交给 `.live`——ARCHITECTURE.md「界面层不得构造引擎传输客户端」的最后一步。随迁的类型级修正：`makeClient` / `coreSettings` / `providerKind` / `hasCredential` 闭包标为 `@MainActor @Sendable`（它们读取 `@MainActor AgentSettingsStore`，调用点全部在主线程会话内；此前 View 版本靠 View 协议的 `@MainActor(unsafe)` 容忍，现在由闭包类型承载）。
- 死代码删除：`AgentAnalysisRetryBoundary.step`（全库零调用点；step→boundary 只保留会话 `retry(at:)` 的单一映射方向）。
- 隔离不对称（有意决策，复审指出后记录；**该项理由经第四轮复核有误，见下条返工——`load` 已改标 `@MainActor @Sendable`**）：`load` 闭包保持非隔离 `@Sendable`——其读取的 `appSettings.repository` / `dataSourceKind` 均为非隔离可访问成员（编译通过即证），再标 `@MainActor` 只会无谓收窄测试注入面；其余四个闭包读取 `@MainActor AgentSettingsStore` 的隔离成员，故标 `@MainActor @Sendable`。

票面偏差补记（此前未记录，评审指出后记录在案）：

1. **用户故事 5 的窄口径**：对话页 View 的源码断言已全部迁移为行为断言；`FinalAcceptanceTests` 对 `AgentFollowUpBar` / `AgentCodeInputView` / `AgentDeterministicSummaryView` 三个视图的既有源码门保留——三者不在本票改造范围（先于本 feature 存在），迁移归各自属主。
2. **「唯一新接缝」超出点名对**：`Dependencies` 实注入七个闭包（spec 点名 load / makeClient，「等闭包」留有地）；coreSettings / providerKind / hasCredential / followUpSessionFactory / traceDirectory 均为构造注入，未新增其他接缝形态。
3. **故事 2 枚举之外的只读状态**：deterministicSummary / diagnosis / rewrites 与已记录的 outcome 一并暴露（deterministicSummary 有独立呈现卡；diagnosis / rewrites 是封口运行伴随内容，理由已记录于 02 票偏差）。

测试证据：`xcodebuild build` SUCCEEDED（无新增警告）；FinanceTests 317/317 绿；`./Scripts/validate_release_gates.sh` PASS；UI 子集（搜索进入分析页全链路、basis 披露宽表、追问入口）3/3 绿——首跑遇 03 票已记录的模拟器 xctrunner「preflight Busy」启动故障（非断言失败），完整重启模拟器后通过。

**2026-08-23 返工（agent，第四轮 /code-review 后）**

第四轮两轴复审命中同一发现（两轴独立命中且经核实属实）：第三轮记录的 load 闭包隔离理由前提为假。返工收口：

- 理由纠错：`AppSettings` 是 `@MainActor final class`（`Finance/Services/AppSettings.swift`），`repository` / `dataSourceKind` 均为 MainActor 隔离的计算成员——`repository` → `provider` 还会改写 `providerCache`（并可能走 UITEST fixture 分支），并非纯读取；「非隔离可访问成员（编译通过即证）」不成立——全工程 `SWIFT_VERSION = 5.0` 且未开严格并发，宽容编译恰恰掩盖了从非隔离 `@Sendable` 闭包读 MainActor 隔离状态的违规（Swift 6 下必炸）。
- 代码修复（等价变换）：`load` 改标 `@MainActor @Sendable`，与四个兄弟闭包一致，隔离由类型承载；`Dependencies` 注释改为覆盖全部五个闭包。调用点唯一（会话 run 方法内，`@MainActor`），生产 `.live` 闭包体逐字不变；测试侧仅 `makeSession` helper 的参数显式类型随改，其余注入点均为闭包字面量自动协变——无行为变化、无测试改写。
- 「无谓收窄测试注入面」一并撤销：五个闭包注入面现在一致地 MainActor，与既有四个闭包的测试实践相同。
- 测试证据：`xcodebuild build` SUCCEEDED 无警告；FinanceTests 317/317 绿；`./Scripts/validate_release_gates.sh` PASS；UI 子集（搜索进入分析页、basis 披露宽表、追问入口）3/3 绿——首跑再次遇 03 票已记录的 xctrunner preflight Busy 启动故障（非断言失败），重启模拟器后通过。
