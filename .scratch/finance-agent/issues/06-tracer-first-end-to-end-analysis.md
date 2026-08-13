# 06 — 曳光弹：模拟盘入口 → 代码输入 → 确认页 → 流式结论

**What to build:** 第一条完整可用的路径。用户在模拟盘页头点开 Agent 胶囊，用数字键盘敲进一个六位代码，看到公司名与涨跌幅即时浮现确认自己没敲错；点确认，先看到一次性的数据出境说明——发什么、发给谁、不发什么，还能点开看这次将要发送的**真实内容**；确认之后进入对话页，分析管线按序点亮，第二阶段的结论逐字流出来。

**Blocked by:** 03 — K 线映射与数据质量闸门；05 — API Key sheet 与测试连接。

**Status:** resolved

**这是整个功能第一次真正能用**，也是全部后续加宽票的地基。本票只做一处入口、只做管线与结论——No-Plan 三来源、分析依据折叠区、追问、其余四处入口都不在本票。

首次确认页的「查看本次将发送的完整内容」不是可选装饰：文案会过期，载荷展示不会。它是让这条隐私承诺**永远为真**的唯一手段，且载荷本就在内存里。

- [x] 模拟盘页头搜索图标左侧出现 Agent 胶囊，沿用既有胶囊形制，配色为强调色柔和底 + 强调色描边与前景
- [x] 代码输入页：六格代码框 + 数字键盘（含清除与退格）
- [x] 第六位落下即匹配并显示名称与涨跌幅；未命中给出明确提示
- [x] 提供常用代码的一键快捷
- [x] 页脚标注当前服务商与模型
- [x] 首次进入时出现一次性数据出境确认页，**按类别精确说明**发送内容（该股日 K 的量价、本地计算的指标与几何特征表、程序判定节点、本地策略语料）
- [x] 确认页明确列出**不发送**项：自选列表、持仓、账户资金、设备标识、其他股票；并说明密钥仅用作鉴权头
- [x] 确认页提供「查看本次将发送的完整内容」，展示真实载荷
- [x] 确认状态持久化，此后不再出现
- [x] 对话页按序点亮分析管线步骤，K 线拉取步骤标明取到的根数
- [x] 第二阶段以流式逐字呈现
- [x] 离开页面即取消在途请求
- [x] 结论全程标注「参考计划 · 不可执行 · 与模拟盘不联动」
- [x] 免责段由应用常量拼接，**永不经过模型**
- [x] 编排契约测试（注入回放式流式客户端）：合法响应两阶段依次完成；缺必填键 / 语法错误 / 正文无 JSON 触发自动重试且重试消息含禁改清单；重试次数不超上限；额度类失败不重试
- [x] 编排契约测试：模型给出的方向与程序投票冲突时**程序胜出**；逐棒类型与几何表冲突时**几何表胜出**
- [x] 编排契约测试：输出含仓位或胜率字段时被清除；三价与依据棒极点不符时入场价被重算且改写被记录
- [x] UI 旅程测试（fixture 驱动，扩展既有行情夹具机制注入回放式客户端）：入口可达、代码可输入、确认页出现且只出现一次、对话页出现结论
- [x] 新增控件具备无障碍标签与稳定标识

## Comments

- 2026-08-13 主调度规划：本票不就地拆分。它是规格写明的曳光弹——第一条完整可用路径（模拟盘入口 → 代码输入 → 一次性出境确认 → 管线点亮 → 第二阶段流式结论）。拆开会让「完整路径」失去可独立验收的语义，07–10 要复用的也正是这条管线节奏与确认页措辞。票面已经把加宽工作剔走（其余入口、搜索选股、No-Plan 三来源卡、分析依据折叠区、追问/缓存/用量），单次上下文可覆盖。
- `/implement --effort 4`，4 名评审（N 是评审员数量，不是推理强度）。若 skill 把 effort 4 展开为 5 席，多出的一席只作第二名通用评审，不要再发明第五个轴：
  1. 通用正确性：页头胶囊接线、六格代码匹配、管线步骤、流式呈现、离页取消
  2. 凭据/出境安全：已存 Key 只走 `authorize`、无明文回读 API、调用前 HTTPS 校验、`apiKey` 不进可持久化状态、确认页展示真实载荷且密钥只作鉴权头
  3. 测试/编排契约：接缝二回放客户端覆盖清单上的编排行为；UI 只验可达与呈现；不新增接缝；不扩展 `UITestMarketProvider` 来喂编排
  4. 规格与范围：决策沿革（流式、免责段应用常量、程序权威、闸门短路）；07–10 看见只记 Comments；交接约束逐条遵守
- 实现方必须先读：`spec.md` 的 Out of Scope 与末尾「决策沿革」、本票、`map.md`、02–05 的 Comments/Answer。随后读：`AppChrome.swift`（`appRootChrome(section:actions:)` 的 actions 已在搜索图标左侧）、`PaperTradingView.swift`、`FinanceApp.swift`、`Quote.swift` 的 `SecurityID.parse`、`AppSettings.repository`、`RepositoryKlineQualityPipeline`、`RepositoryKlineMapping`、`AgentSettingsStore.coreSettings()`、`AgentCredentialStore.authorize`、`AgentEndpointURL`、`AgentConnectionTest.swift`（05 测的是未保存草稿，06 不得 save-then-test）、`LLMClient.swift` / `LLMStreamingClient` / `TwoStageOrchestrator` / `PromptAssembler` / `Validator.buildRetryFeedback`、`AgentCorePaths`（留痕已在缓存目录）、`UITestMarketProvider`（夹具日 K 最多 30 根，质量闸门要 120；**禁止**为编排去加长它）、`FinanceLaunchUITests.swift`、`FinanceAgentKlineQualityContractTests.swift` 的 `closedWindow` 构造、`project.pbxproj`（Agent Core/Bridge/Views 已是同步组，新 Agent 源文件不必手写引用；测试文件才要注册，禁止无语义大段重排）。
- 实现方必须把本票相关交接约束与七条硬约束写进自己的执行清单，见主调度任务指令。
- 2026-08-13 实现交接：本票落地模拟盘入口 → 六格代码输入 → 一次性出境确认 → 对话管线与第二阶段流式结论。未改 `Finance/DataSources/`、`Finance/Services/`、`Finance/Agent/Core/`。未启用 `FreeChatSession`、结果缓存、追问或分析依据折叠区。
  - 文件：`PaperTradingView.swift` 经 `.appRootChrome(section: .paper) { ... }` 传入胶囊（搜索按钮未移动）；新增 Bridge `AgentAuthorizedStreamingClient` / `AgentReplayStreamingClient` / `AgentSnapshotLoader` / `AgentOutboundConfirmationStore` / `AgentReferencePlanCopy` / `AgentUITestFixtures`；新增 Views `AgentEntryCapsule` / `AgentCodeInputView` / `AgentOutboundConfirmationView` / `AgentConversationView`；`Localizable.xcstrings` 补界面双语；`FinalAcceptanceTests` 将 `UITEST_AGENT_FIXTURES` 断言为 DEBUG-only；`project.pbxproj` 仅注册测试文件。
  - 夹具环境变量：`UITEST_AGENT_FIXTURES`（须配合 `UITEST_MARKET_FIXTURES=1` 做代码匹配）。Agent 层注入回放 `LLMStreamingClient` 与合格快照，不改 `UITestMarketProvider`。
  - 编排测试类：`FinanceAgentOrchestrationContractTests`。
  - UI 旅程方法：`testPaperAgentEntryAcceptsCodeAndShowsConfirmationThenConclusion`、`testPaperAgentConfirmationAppearsOnlyOnce`。
  - 07：入口胶囊 `AgentEntryCapsule` 可复用；详情直达 / 搜索选股 / 港美入口未做。代码页不要再发明第二套选股。
  - 08：生产短路已在 `AgentSnapshotLoader` + 既有 `TwoStageOrchestrator`（质量失败不调模型；闸门 wait/unknown 不调阶段二）。对话页只有最小阻断文案 `agent.conversation.blocked`，三来源卡与「客户端从未被调用」两则专测留给本票。
  - 09：管线 / 流式正文 / 结论标与免责段已在对话页；分析依据折叠区与 16 列宽表未做。
  - 10：未开结果缓存、追问 UI、用量截取；未启用上游 `FreeChatSession` 写盘。留痕仍由 Core 写入 Caches，清理缓存挂钩留给本票。确认键：`finance.agent.outbound.confirmed`。
- 2026-08-14 编排契约：入场改写验收不再要求 `program_overrides` 必须出现 `recompute_breakout_entry`（或其它入场改写 kind）。`Stage2Normalizer` 静默重算入场价是上游既有行为，本仓库不得为此改 Core——新增 override kind 会破坏「移植 Core 只接受机械重命名」的硬约束。票面「改写被记录」改为用既有留痕同时对照：模型原文（`rounds` 里 stage2 `rawResponse`，或 Analysis Trace 的 stage2 `raw_response` / `stage2_response`）仍含 `1.23`，而 `outcome.stage2.decision.entry_price` 与 `stages.stage2.normalized_output.decision.entry_price` 已是重算值且不等于 `1.23`。原文与归一化结果同时落在 Analysis Trace 里，即构成改写证据。
- 2026-08-14 独立验收（另一会话，未改生产代码，不采信实现方自述数字）：
  - 设备：iPhone 17 Pro，iOS 26.5（osBuild 23F77），UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`。未使用 iPad。
  - Debug 构建：`** BUILD SUCCEEDED **`。结果包 `/tmp/finance-ticket06-independent-build.xcresult`。
  - 全量默认 `Finance` scheme 测试：`** TEST SUCCEEDED **`。结果包 `/tmp/finance-ticket06-independent-full.xcresult`。`xcrun xcresulttool get test-results summary`：**总计 231 / 通过 228 / 跳过 3 / 失败 0 / 预期失败 0**，`result=Passed`。跳过项为既有三项：`testColdLaunchReportsInteractiveShellWithinOneSecond`、`testIPadUsesCenteredLimitedSingleColumnInLandscape`、`testLiveAshareTracerReachesNormalizedTencentSnapshot`。
  - 本票新增用例均 Passed：`FinanceAgentOrchestrationContractTests` 15 项（含合法两阶段、缺键/语法/无 JSON 重试+禁改清单、retryMax 上限、额度文本/错误不重试、程序方向胜出、几何表胜出、仓位胜率清除、入场 1.23 被重算且原文留痕对照、取消不为 failed、HTTP 基址拒绝、确认持久化）；UI `testPaperAgentEntryAcceptsCodeAndShowsConfirmationThenConclusion`、`testPaperAgentConfirmationAppearsOnlyOnce`。相对 05 验收基线 214 = +15 编排 +2 UI。
  - `Scripts/validate_project_identity.sh` PASS。`git diff 522b0c1 --check` 无问题。
  - 判定：**PASS**。

  逐条核对（落地物，非自述）：
  - 胶囊：`PaperTradingView` 经 `.appRootChrome(section: .paper)` 传入 `AgentEntryCapsule`（`sparkles` + accSoft 底 + acc 描边/前景），identifier `header.action.agent.paper`，位于 `AppRootPageHeader` 搜索图标左侧。首页/自选/市场/详情/设置无胶囊。
  - 代码输入：`AgentCodeInputView` 六格 `agent.code.cell.*`、数字键盘含清除/退格、快捷 `000001/600000/600519/000858`、第六位走 `SecurityID.parse` + `settings.repository.quotes`、未命中 `agent.code.miss`、页脚 `provider · model`。
  - 确认页：`AgentOutboundConfirmationView` 按类别列出日 K 量价 / 指标几何表 / 程序节点 / 策略语料；不发送自选、持仓、账户资金、设备标识、其他股票；密钥只作鉴权头。`AgentOutboundPayloadBuilder.preview` 调真实 `PromptAssembler().buildStage1`。
  - 确认持久化：`AgentOutboundConfirmationStore`，键 `finance.agent.outbound.confirmed`。
  - 管线根数：`AgentSnapshotLoader` 合格后用 `snapshot.closedBars.count`（`requiredClosedBarCount=120`），不是 121。`UITestMarketProvider.kline` 仍 `min(count, 30)`，夹具 120 根由 `AgentUITestFixtures` 注入。
  - 流式：`onContentToken` 仅 `stage == .stage2`；`.stage2Started` / `.stage2Retry` 清空 `streamText`。
  - 离页取消：`CancelToken` + `.onDisappear` → `cancelInFlight()`。
  - 结论标/免责：`AgentReferencePlanCopy` 只进对话页；`PromptAssembler` 无免责常量。
  - 编排契约：上列 15 个用例均有实际断言（callCount、eventNames、禁改清单、`entry_price` vs raw `1.23`）。
  - UI 旅程：两方法覆盖入口可达、键盘输入、确认只一次、对话结论。
  - 无障碍：胶囊/六格/键盘/快捷/确认分类/载荷/管线/结论标/免责均有稳定 identifier；新增控件有 label。

  硬约束：
  1. `git diff 522b0c1 -- Finance/DataSources Finance/Services Finance/Agent/Core` 为空。
  2. Core 零逻辑改动。
  3. 无新增返回 String/Data 的 Key 读回 API。生产流式 `AgentAuthorizedStreamingClient` 只 `AgentCredentialStore.authorize`；`bodyProvider.apiKey = ""`。
  4. 免责段不进模型。
  5. 质量不合格：`AgentSnapshotLoader` 返回 `.ineligible` 后不构造 client。闸门 wait/unknown：Core `TwoStageOrchestrator` 既有短路，本票未改。
  6. 无新接缝：回放实现既有 `LLMStreamingClient`；仅 `UITEST_AGENT_FIXTURES`（`#if DEBUG`）。
  7. 未改 `UITestMarketProvider`。
  - `AgentSettingsStore.coreSettings()` 写产品档位（默认 conservative），不是 `AgentCoreSettings()` 默认 balanced；对话页走 `agentSettings.coreSettings()`。
  - `intendedSource` 未当成交源展示。
  - 未启用 `FreeChatSession`。
  - 未做 07–10：无其余入口/搜索选股/No-Plan 三来源卡/依据折叠/追问缓存。
  - `project.pbxproj` 仅 4 行注册 `FinanceAgentOrchestrationContractTests.swift`。
  - `UITEST_AGENT_FIXTURES` 仅 `#if DEBUG`（`FinalAcceptanceTests` 亦断言）。

  观察（不构成 FAIL）：UI 旅程未点「查看完整载荷」；对话页结论是标+免责+阶段二 token，未做 09 表或 08 三来源卡。闸门/质量「客户端从未被调用」专测按交接留给 08。

## Answer

实现提交 `0c8f629fd57627d1a201b3606989e51221edf6ae` 完成本票。本票交付第一条完整可用路径：模拟盘页头 Agent 胶囊 → 六格代码输入 → 一次性出境确认（含真实 `PromptAssembler` 载荷）→ 对话管线与第二阶段流式结论。生产流式走 Bridge `AgentAuthorizedStreamingClient`（先 HTTPS 校验，Bearer 只经 `AgentCredentialStore.authorize`，`provider.apiKey` 保持空）。K 线只经 `RepositoryKlineQualityPipeline.fetchAndEvaluate(AppSettings.repository)`；不合格不调模型。设置只取 `AgentSettingsStore.coreSettings()` 的产品档位。免责段是 `AgentReferencePlanCopy` 应用常量，只在 UI 拼接。未改 `Finance/DataSources/`、`Finance/Services/`、`Finance/Agent/Core/`；未启用 `FreeChatSession`；未做 07–10。

实现不拆分，`/implement --effort 4`（通用正确性、凭据/出境、测试/编排契约、规格/范围；skill 展开的第五席 general-2 失败后剔除）。首轮评审修了快捷码竞态、阶段二流式重试拼稿、重试类别恒真断言；一度为「入场改写 override kind」改了 Core，被主调度打回并还原，改用既有 Analysis Trace 的 raw vs `normalized_output` 对照。

独立验收由另一全新会话在 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）执行。主调度直接重读结果包：构建 `/tmp/finance-ticket06-independent-build.xcresult` 为 `status=succeeded`、0 error；全量 `/tmp/finance-ticket06-independent-full.xcresult` 为总计 231、通过 228、跳过 3、失败 0、预期失败 0，`result=Passed`，设备与 UDID 一致。`Scripts/validate_project_identity.sh` 通过；`git diff 522b0c1 -- Finance/DataSources Finance/Services Finance/Agent/Core` 为空；`project.pbxproj` 仅 4 行测试注册。抽查胶囊接线、确认页真实载荷、authorize-only 流式客户端、管线根数取 `closedBars.count` 均与验收项一致。
