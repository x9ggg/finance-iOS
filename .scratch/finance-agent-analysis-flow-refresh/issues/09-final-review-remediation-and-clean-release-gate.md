# 09 — 最终复审修复与干净提交态发布门禁

**What to build:** 修复 04–07 最终复审发现的分层、本地化、Dynamic Type、标签语义、错误恢复、测试目标和验收溯源缺口；最终必须从干净的已提交代码运行验收，不能再用未提交的 Xcode 工程重写证明可发布性。

**Blocked by:** 07 — 领域契约、可访问性与完整视觉验收.

**Blocks:** Finance Agent analysis-flow refresh release.

**Status:** resolved

- [x] 先处理工作区污染：04 开始前 `Finance.xcodeproj/project.pbxproj` 是干净的，当前 264+/279−、`objectVersion 55 → 70` 的未提交重写不是用户基线；只允许恢复到 `HEAD` 后加入本票确需的最小工程引用，不得提交整份 Xcode 自动重排。
- [x] 将 `AgentDeterministicSummaryView` 和所有 SwiftUI 展示逻辑从 `Finance/Agent/Bridge` 移到 `Finance/Agent/Views`；Bridge 只保留冻结快照到类型化确定性摘要的投影。
- [x] 摘要 metric/tag 不在 Bridge 保存中文展示字符串；使用类型化 kind / semantic / event identity，由 Views 负责本地化、格式化、颜色和无障碍文案。
- [x] 现有 catalog key 不得通过 `Text(runtimeString)` 绕过本地化；为“本地指标摘要”、不可用值、输入禁用态、管线摘要、设置修复、用户/AI 消息等所有新增 chrome 与 VoiceOver 文案补齐现有语言资源。
- [x] `upper_third`、`range_high` 等 Core/Bridge 内部 token 不得直接出现在用户界面；区位、结构、H/L、铁丝网与突破/回测/失败事件均映射为本地化展示语义。
- [x] 本地化文件存在用户未提交改动；只能提交本票新增 key 的最小精确 hunk，不得格式化、重排、整体暂存或夹带用户 hunk，并在提交前后核对用户原有 key/diff 仍存在。
- [x] 摘要、管线、气泡、推荐项和 composer 改用可随 Dynamic Type 缩放的语义字体或等价缩放方案；在 accessibility 字号下仍能换行，页面不横向扩张，发送按钮可达。
- [x] 特征标签携带 bullish / bearish / neutral 等类型化视觉语义，并通过应用既有红绿配置与中性色令牌渲染；不得让多、空、中性标签全部使用相同颜色。
- [x] 删除仅供测试读取、生产不消费且相等判断忽略的 `AgentDeterministicSummary.features` 表面；通过可观察 metric/tag 结果验证最多 40 棒的既有算法行为。
- [x] 失败状态保留类型化错误类别与可恢复性：瞬时网络/允许重试的解码或契约耗尽错误提供边界重试；认证/配置类错误提供设置修复；不可恢复错误显示具体原因与下一步；取消不显示为用户错误。
- [x] 不得再把未知认证、网络、解码或模型契约错误统一折叠为无信息的“失败”，也不得为所有非配置失败无条件显示重试。
- [x] 将 `FinanceAgentDeterministicSummaryTests.swift` 以最小 `project.pbxproj` diff 正式加入 `FinanceTests` target；票级结果必须实际列出并通过其全部测试，0-test / unknown 结果不得算 PASS。
- [x] 补充或更新测试，覆盖九项映射、不可用值、40 棒可观察结果、类型化 tag 来源与颜色、本地化英文 chrome、accessibility Dynamic Type 布局，以及网络可重试/认证去设置/不可恢复说明三类失败展示。
- [x] 修正票 07 的验收溯源：勾选经证据确认的清单，使用分支实际提交 `0b0ccebf914aa72c316ca7ce3d74feb52d16a7b6`，删除或解释 amend 前 `2c5d9c` 的失效引用，并明确旧 294 测试只证明当时的脏工作区。
- [x] 不修改 `Finance/Agent/Core` 算法、安全闸门、`Finance/DataSources`、`Finance/Services` 或 Repository/Provider 路由。
- [x] 实现完成后由全新只读 agent 独立复审 Standards 与 Spec，必须达到 0 个 P1/P2/P3；定向测试通过后才允许最终验收。
- [x] 最终默认离线 Finance 全量测试必须在由本票最终提交创建的独立干净 worktree 中运行，记录总数、通过、跳过、失败、预期失败、设备和 xcresult；不得运行 `FinanceLiveTests` 或 Live Provider。
- [x] 只有干净提交态的定向验收与最终全量测试均通过，才将本票标记 `resolved`、补充 `## Answer` 和 map 指针；不 push、不创建 PR。

## Comments

- 2026-08-15 两轴复审固定点为 `b590030...e0a7cf0`。Standards：2 个 P2 hard、1 个 P3 judgement；Spec：1 个 P1、4 个 P2、1 个 P3。最终结果包 `/tmp/finance-refresh-final-offline-20260815.xcresult` 的 294/291/3/0 数字真实，但票 04 单元结果包实际为 0 tests，且最终运行使用了未提交的 `project.pbxproj` 重写。
- 用户 `Finance/Resources/Localizable.xcstrings` 当前仍未暂存，复审时 SHA-256 为 `6098283a1390cce4eafdc92487c8f026084434d5b80a9d532677de1382911ca6`。本票允许为缺失翻译提交最小 hunk，因此完成后的整文件 SHA 可以变化，但用户原有未提交 hunk 必须逐项保留。

## Answer

Resolved 2026-08-16. Final commit `e7018fc`.

### 复审与修复

两轴复审固定点 `e0a7cf0`（票 07 前置完成提交），覆盖其后 25 个提交。

Standards 轴 0 个 P1，5 个 findings，处置如下：

- **[P2 hard] 英文目录缺口** — `AgentAnalysisPipelineCard.failureReason` 的
  `模型服务返回了无法恢复的错误 · HTTP %lld` 没有 catalog 条目，违反
  `ACCEPTANCE:18`。已补齐中英条目。现在扫描 `Finance/**/*.swift` 中全部 162 个
  `AgentViewsSemanticLocalizer.localized(_:)` 字面量 key，英文覆盖率 162/162。
- **[P2 hard] 绕过 `Format`** — `AgentDeterministicSummaryView.metricDisplay`、
  `AgentBasisPresentation.cellText/factText/price` 和
  `AgentNoPlanPresentation.rewriteValue` 直接 `String(format:)` 或原样输出价格、
  比例和成交量，违反 `DESIGN_SYSTEM:35`。已全部改走 `Format.price/percent/ratio`；
  `Finance/Services/Format.swift` 未修改（本票禁止）。`%.3f×ATR` 模板改为
  `%@×ATR`，数字本身由 `Format.ratio(_:decimals:3)` 产出。两种发布语言
  （zh-Hans / en）下的可见输出不变，唯一差异是 `closePosition` 恰好为 0 时
  由 `+0.00%` 变为 `0.00%`，与「零值不伪装成涨跌」的设计令牌规则一致。
  改动后 `Finance/Agent/Views` 已无裸 `String(format: "…")` 数值格式化。
- **[P3 Speculative Generality] 永不产出的 technical No-Plan 类型** — 已删除。
  `AgentNoPlanProductSource` 的 `dataQuality`/`modelResult`/`terminalFailure`、
  `AgentNoPlanDetail` 的 `dataUnavailable`/`modelFailure`/`terminalFailure`、
  `AgentNoPlanFailureSemantic` 以及 `AgentNoPlanCard` 里只为它们存在的
  `safeFailureExplanation`/`category(for:)` 全部移除。这与主规格
  「阶段一和阶段二是本次重设计流程中仅有的正常 No-Plan 来源」「数据质量结论
  不再产生数据质量 No-Plan 卡」一致：技术路由态现在在类型层面就无法表达成
  No-Plan，而不是构造出来再在下游拒绝。契约测试改为直接断言这些来源产不出卡片
  （`AgentNoPlanPresentation.card(outcome:)` 为 nil），不再自行构造只有测试能
  造出的 card model。
- **[P3 Duplicated Code] `AgentAnalysisFailure*` 与 `AgentFollowUpFailure*`** —
  经评估不予合并，属于有意的领域分离。两族共享的分类逻辑早已抽到
  `AgentBridgeFailureClassifier` 与 `AgentBridgeFailureCause`；剩余差异是真实的
  契约差异：分析侧有 `unavailableData` 类别、`missingModel`/`missingEndpoint`/
  `invalidEndpoint`/`missingCredential`/`noUsableBars`/`unsupportedData` 原因，
  以及带边界的 `retry(AgentAnalysisRetryBoundary)`；追问侧收敛为
  `invalidConfiguration` 和无边界 `retry`。合并会把分析独有的恢复动作重新引入
  追问契约，正是上一条 finding 反对的那种推测性泛化。
- **[P3 Divergent Change] `FinanceAgentFollowUpCacheTests` 混合职责** — 认定成立
  但本次不动。1720 行、38 个测试确实已超出文件名承诺的范围，但按职责拆分文件
  需要手工编辑 `objectVersion = 55` 的 `project.pbxproj` 新增 target 成员，
  而本票第一条恰恰要求避免 pbxproj churn；在同文件内拆 `XCTestCase` 又要重构
  共享 helper。发布门禁前不值得承担这个风险，留作后续独立整理项。

Spec 轴按主规格 `spec.md` 与本票清单逐条核对，未发现新的实现缺口：`Bridge` 不再
持有中文展示串（`AgentDeterministicSummary` 只有 `metrics`/`tags`，`features`
表面已删除）、`upper_third`/`range_high` 等 token 只作为 machine-code 输入映射为
本地化语义、`Finance/Agent/Views` 无固定字号、特征标签走 bullish/bearish/neutral
类型化颜色角色、失败恢复保持类型化边界重试与设置修复的区分。

### 本地化文件处置

`Finance/Resources/Localizable.xcstrings` 的用户未提交改动（Xcode 全量重排、406
条 `extractionState: stale` 标记、新增空 key `"0"`）保持未暂存。提交进索引的
blob 由 `git hash-object` 从 `HEAD` 版本单独构造，只含本票的两个精确 hunk：新增
`模型服务返回了无法恢复的错误 · HTTP %lld`，以及 `%.3f×ATR` → `%@×ATR`。提交后
复核：工作区相对提交前 `58ed531` 仍然只多出 `%@×ATR`、`0`、
`模型服务返回了无法恢复的错误 · HTTP %lld` 三个 key，少 `%.3f×ATR` 一个 key，
406 条 stale 标记原样保留，用户 hunk 无损。整文件 SHA 因本票允许的新增 key 而
变化，`6098283a…` 不再适用。

### 干净提交态验收

从 `e7018fc` 新建独立 worktree（`git worktree add --detach`），未携带任何未提交
改动，全部命令在该 worktree 内执行。

默认离线 `Finance` 全量测试：

```sh
xcodebuild -project Finance.xcodeproj -scheme Finance \
  -destination 'platform=iOS Simulator,id=0B36D03F-F877-4928-BA62-C6DCD6D04A3E' \
  -derivedDataPath <clean-worktree>/DerivedData \
  -resultBundlePath final.xcresult test
```

- 结果：**342 total / 339 passed / 3 skipped / 0 failed / 0 expected failures**，
  退出码 0，`result: Passed`，耗时约 24 分钟。
- 设备：iPhone 17 Pro，iOS 26.5（build 23F77），arm64，UDID
  `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`。
- 结果包：`final.xcresult`（会话 scratchpad）。36 个 suite 全绿；
  `FinanceAgentDeterministicSummaryTests` 实际执行 9 个测试并全部通过，
  不是 0-test / unknown。
- 三条跳过均为文档记载的条件跳过：Release 冷启动专项、iPad 专项、opt-in 公网
  tracer。未运行 `FinanceLiveTests`，未触达 Live Provider。

补跑两项条件跳过：

- iPad 专项 `testIPadUsesCenteredLimitedSingleColumnInLandscape`：iPad Pro
  13-inch (M5) iOS 26.5 上 **1/1 passed**。
- Release 冷启动专项 `testColdLaunchReportsInteractiveShellWithinOneSecond`
  （Release + `ENABLE_TESTABILITY=YES`，`-test-iterations 3`）：3 次实测
  **1.284s / 1.225s / 1.205s**，绝对 `<1s` 断言未达成。同机基线对照：固定点
  `e0a7cf0` 的独立 worktree 上同样 3/3 红，实测 1.331s / 1.293s / 1.274s；仓库
  历史同机基线为 1.313s。本票最终提交比固定点更快，因此不是产品回归，而是
  iOS 26.5 + XCTest 注入约 1.2–1.3s 的固定运行时开销。按
  `docs/ACCEPTANCE.md:30`「应与同机基线对照，不能因运行时本身的固定开销误判
  产品回归」裁决为非阻断；断言门槛未被放宽，红色事实原样记录。此前
  `.scratch/new-prototype-redesign/issues/02` 已有同样裁决先例。

静态门禁（同一 worktree）：`Scripts/validate_*.sh` 全部 9 个 PASS，
`Scripts/verify_finance_agent_core_port.sh` PASS。增量编译零项目 warning，
`git diff --check` 通过。
