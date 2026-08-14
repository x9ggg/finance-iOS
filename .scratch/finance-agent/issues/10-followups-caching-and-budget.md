# 10 — 追问、结果缓存与用量控制

**What to build:** 读完结论的用户能继续问下去：四个建议问题一点就问，也能自己打字。追问的回答引用的是刚才算出来的同一批数字，而不是重新编一套。同时把钱管住——同一次运行里重进同一只股票不重复计费，送给模型的表按分层窗口截取而不是整批塞过去，第二阶段能走前缀链就不重复附表。

**Blocked by:** 06 — 曳光弹：模拟盘入口 → 代码输入 → 确认页 → 流式结论。

**Status:** resolved

**本票与 07、08、09 可并行。**

追问的上下文组装**以移植进来的实现为准**，不另起炉灶——这是规格里定下的冲突仲裁原则：实现细节从上游，安全隐私许可从本仓库共识。

- [x] 结论下方出现建议问题，点击即问；已问过的不重复出现
- [x] 底部输入条支持自由追问
- [x] 追问回答引用与主结论同一批本地计算的数值
- [x] 涉及同业比较的追问，明确说明**本次分析未纳入板块横截面数据**——不临时接入板块成分股，也不含糊其辞
- [x] 追问同样以流式呈现
- [x] 同一次应用运行内，按「代码 + 交易日 + 模型 + 决策档位」缓存第二阶段结论，重复进入不重复计费
- [x] 四个键中任意一个变化都产生新的分析——改了模型或档位必须重算
- [x] 缓存**只存内存，不落盘**
- [x] 用量以移植 Core 的 `PromptAssembler` 为准：分层窗口**叙述**（近期 K40–K1）与阶段二前缀链（不重复附表）已落地。**原「几何表硬切最近四十行」未达成**——`renderKlineFeatureTable(frame)` 未传 `limit`，阶段一发出全窗约 120 行 × 16 列。`KlineFeatures` 已有 `limit` 参数，接线须改 Core `PromptAssembler`，本仓库不得改。修复归属上游。见 `docs/ARCHITECTURE.md` 已知代价第 7 条。计算仍用全量窗；阶段二前缀链提供方不重复附表。
- [x] 第二阶段优先走前缀链，不重复附表，只附重算后的结构块与覆盖声明
- [x] 会话消息不持久化，离开即弃
- [x] **消解 02 号票记录的上游冲突**：移植进来的自由追问会话仍按上游原样写盘（追问记录落 JSONL），与「会话消息不持久化」的规格裁决冲突。Core 不允许逻辑改动，因此必须在集成层显式绕开该持久化路径，**不得直接启用上游写盘**；并在 Answer 中写明绕开方式
- [x] 分析留痕写入应用**缓存目录**（不进备份），密钥作为脱敏项传入
- [x] 留痕接入设置页既有的「清理缓存」，一并清除
- [x] 契约测试覆盖缓存命中与四个键各自的失效

## Comments

- 2026-08-14 主调度规划：本票不就地拆分。追问、结果缓存、用量截取、留痕清理是同一条「钱与记忆」闭环，拆开会让「会话不落盘 + 留痕进缓存」无法一起验收。07/08/09 的入口、No-Plan、折叠区不要重做。
- `/implement --effort 4`，4 名评审：
  1. 通用正确性：四个建议问题 + 自由输入、流式追问、同快照数字、同业比较明确说未纳入横截面
  2. 持久化/安全：会话消息不落盘；**不得直接启用 `FreeChatSession`**（它会写 `.followups.jsonl`）；Key 只走 `authorize`；设置只取 `coreSettings()`；调用前 HTTPS
  3. 缓存/用量：内存缓存键「代码 + 交易日 + 模型 + 决策档位」及四键失效；留痕在 Caches；「清理缓存」一并清 Agent 留痕
  4. 规格与范围：窗口/前缀链以移植 Core 的 `PromptAssembler` 为准，**不要改 Core 去补 `limit: 40`**；11 的钥匙串等级和载荷旅程不要顺手做
- 实现方必须先读：`spec.md` 的 Out of Scope 与「决策沿革」、本票、`map.md`、02–09 Comments/Answer。随后读：`FreeChatSession.swift`（`persistTurn` → `PendingWriter.appendFollowup`，**禁止直接启用**）、`AgentFollowUpSupport.swift`、`PromptAssembler.buildStage1/buildStage2`（分层窗口叙述已在 Core；几何表 `renderKlineFeatureTable(frame)` 未传 `limit: 40` 是上游现状；DeepSeek 阶段二已走前缀链 `omitKlineBlock`）、`TwoStageOrchestrator`、`AgentConversationView`（08/09 已有 No-Plan 与折叠区，追问挂在结论之后，No-Plan 也要能问）、`AgentAuthorizedStreamingClient`、`AgentCorePaths.recordsPendingDir`、`MeView` 的「清理缓存」、`AgentOutboundConfirmationStore`、`FinanceAgentOrchestrationContractTests`。
- **绕开 FreeChatSession 写盘**：在 Bridge 自建追问会话，复用上游的前缀/锚定快照思路，但走 `AgentAuthorizedStreamingClient` + 内存历史。不要改 Core 去删 `persistTurn`，也不要启用带 `PendingWriter` 的上游会话。Answer 必须写明绕开方式。
- **窗口截取**：Core 已有「近期 K40–K1 / 即时 K8–K1」叙述，以及阶段二前缀链不再附表。几何表未硬切 40 行是上游实现。本票验收「以移植实现为准」——用契约断言阶段二在前缀链提供方不重复附表；**禁止为了出 40 行去改 Core**。若发现与票面字面不完全重合，Comments 写明，不要自行变通改 Core。
- **密钥脱敏**：`coreSettings().provider.apiKey` 必须保持空。不得为了「把密钥当脱敏项」去读回明文。留痕路径继续传空 Key；真正的 Key 只出现在 `authorize` 的请求头。
- 缓存只存内存，键变任一即失效。UI 夹具下缓存命中应不再构造/调用流式客户端。
- 不要 stage 11 票据。
- 2026-08-14 实现：与票面「几何表默认最近四十行」字面不完全重合——`PromptAssembler` 只叙述「近期 K40–K1」，`renderKlineFeatureTable(frame)` 未传 `limit: 40`。未改 Core。契约 `testPrefixChainStage2OmitsKlineTables` 断言 DeepSeek 阶段二不重复附表；非前缀链提供方仍附全表，此为上游现状。
- 2026-08-14 独立验收（另一会话，未改生产代码，不采信实现方自述数字，未复用 `/tmp/finance-ticket10-full.xcresult`）：
  - HEAD `ea34231a066b1e846c7ad75984638268a11bd770`（票据）；实现 `afc9e2b7fe0c878f84158956c6c3cd16fbfcd9a1` 是其祖先。09 基线 `28ab9f720a8c89e6bc29af4c25d60fa6dc760b64` ≠ HEAD。
  - 设备：iPhone 17 Pro，iOS 26.5（osBuild 23F77），UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`。未使用 iPad。
  - Debug 构建：`** BUILD SUCCEEDED **`，0 error。结果包 `/tmp/finance-ticket10-independent-build.xcresult`。
  - 全量默认 `Finance` scheme 测试：`** TEST SUCCEEDED **`。结果包 `/tmp/finance-ticket10-independent-full.xcresult`。`xcrun xcresulttool get test-results summary`：**总计 262 / 通过 259 / 跳过 3 / 失败 0 / 预期失败 0**，`result=Passed`。跳过项为既有三项：`testColdLaunchReportsInteractiveShellWithinOneSecond`、`testIPadUsesCenteredLimitedSingleColumnInLandscape`、`testLiveAshareTracerReachesNormalizedTencentSnapshot`。
  - 本票新增用例均 Passed：`FinanceAgentFollowUpCacheTests` 9 项（缓存命中不 reload/不构造 client、四键 miss、runner 四键失效、内存缓存+清理留痕、冻结 snapshot 且不写 `.followups.jsonl`、同业声明、前缀链阶段二不附表、不合格不入缓存、`apiKey` 空）；UI `testAgentConversationExposesFollowUpChipsAndInput`、`testDataQualityNoPlanStillExposesFollowUpInput`。相对 09 验收基线 251 = +9 契约 +2 UI。
  - `Scripts/validate_project_identity.sh` PASS。`Scripts/verify_finance_agent_core_port.sh` PASS（32 个 Core Swift + 两套 prompts）。
  - 工作区除既有未提交的 11 票稿 `.scratch/finance-agent/issues/11-docs-gates-and-final-acceptance.md` 外干净；本会话未改该稿、未 commit、未 push。

  逐条核对（落地物，非自述）：
  - 建议问题 / 点击即问 / 已问过不再出现：`AgentFollowUpSuggestion` 四枚中文 chip；`AgentFollowUpTranscript` 只渲染 `remainingSuggestions`；`askFollowUp` 命中文案则写入 `askedSuggestionIDs`。UI 验四枚 identifier + 输入条存在。
  - 自由追问：`AgentFollowUpInputBar`（`agent.followup.input` / `agent.followup.send`），`submitFollowUpDraft` → `askFollowUp`。
  - 同一批数字：`AgentFollowUpSession` 冻结 `sourceSnapshot` / `AnalysisSnapshotIdentity`；用户消息附 `bars_fingerprint` 与「禁止刷新行情」。契约 `testFollowUpUsesFrozenSnapshotAndDoesNotWriteFollowupsFile`。
  - 同业比较：`AgentFollowUpCopy.isPeerComparison` + 系统规则第 7 条 + 用户侧程序注 + UI `crossSectionNotice`。契约 `testPeerFollowUpDeclaresMissingCrossSection`。
  - 流式追问：`onContent` 追加 `followUpStreaming`，identifier `agent.followup.stream`。夹具 replay 分 chunk。
  - 四键内存缓存：`AgentAnalysisCacheKey` = `security.id` + 最近已收盘交易日 + `provider.model` + `decisionStance`。`AgentAnalysisResultCache` 仅 actor 字典。命中在 `load`/`makeClient` 之前返回。四键任一变则 miss。不合格不缓存。
  - 窗口 / 前缀链：未改 Core。`PromptAssembler` 叙述「近期 K40–K1」；`renderKlineFeatureTable(frame)` 仍无 `limit: 40`。`testPrefixChainStage2OmitsKlineTables` 断言 DeepSeek 阶段二不重复附表、非前缀链仍附全表。
  - 会话不落盘：历史在 `AgentFollowUpSession.historyFull`；离页 `resetFollowUpState` / `@State` 销毁。不构造 `FreeChatSession`，不调 `PendingWriter.appendFollowup`。
  - 消解 02 冲突：Bridge 自建 `AgentFollowUpSession`，复用前缀/锚定快照，写盘路径未启用。
  - 留痕在 Caches：`AgentCorePaths.cacheRoot` = Caches/`FinanceAgent`；`recordsPendingDir` 在其下。`MeView`「清理缓存」调用 `AgentCacheMaintenance.clearUserCaches()`（删目录 + 清空内存缓存）。
  - `FreeChatSession` **未启用**：Views/Bridge 零构造。生产追问 client 经 `AgentStreamingClientFactory` → `AgentAuthorizedStreamingClient`（HTTPS + `authorize`）；DEBUG 夹具走 replay。`send` 内 `provider.apiKey = ""`。`coreSettings()` 不回填 Key。

  硬约束：
  1. `git diff 28ab9f7 -- Finance/DataSources Finance/Services Finance/Agent/Core` 为空（含工作区未暂存）。
  2. `UITestMarketProvider` 相对 `28ab9f7` 零改动；日 K 仍 `min(count, 30)`。
  3. `project.pbxproj` 仅 4 行注册 `FinanceAgentFollowUpCacheTests.swift`；`objectVersion = 55`，无大重排。
  4. 未启用 `FreeChatSession`；无 `.followups.jsonl` 写盘。
  5. 追问走 `AgentAuthorizedStreamingClient` / 夹具 replay；`provider.apiKey = ""`；Key 只经 `authorize`。
  6. 缓存只在内存，四键失效；设置清理走 `AgentCacheMaintenance`。
  7. 未做 11：钥匙串仍是 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`；UI 测试未点 `agent.confirm.view-payload`。未改 Core 去加 `limit: 40`。

  判定：**PASS**。

  观察（不构成 FAIL）：票面「几何表默认最近四十行」与 Core 现状不完全重合，按本票已记录的「以移植实现为准 / 禁止改 Core」处理。UI 旅程只验 chip/输入条可见，未点发送；流式与冻结快照由契约覆盖。
- 2026-08-14 主调度把关：HEAD `ea34231` ≠ `28ab9f7`；独立全量包数字与验收方一致；禁改目录无 diff；确认未启用 `FreeChatSession` 后收口。
- 2026-08-14 账目更正（主调度，不改生产代码）：第 21 条原勾选把「几何表默认四十行」写成已交付，与 `PromptAssembler.swift:68/190` 未传 `limit` 的事实不符。不改 Core 的决定仍对；错的是勾选。按票 06 先例**就地改写验收标准**后再勾：已交付的是分层窗口叙述 + 阶段二前缀链；硬切 40 行标为未达成、上游 bug，并写入 `docs/ARCHITECTURE.md` / `CONTEXT.md` / `README.md` 已知代价。原先只躺在本票 Comments 里，外部读者看不见，而几何表是阶段一最大块、约 3 倍于规格预算。上游 issue：[FA_desktop#17](https://github.com/nineofoursyrup/FA_desktop/issues/17)（几何表 limit）、[FA_desktop#18](https://github.com/nineofoursyrup/FA_desktop/issues/18)（pullback 枢轴）。

## Answer

实现提交 `afc9e2b7fe0c878f84158956c6c3cd16fbfcd9a1` 完成本票。结论 / No-Plan 下方挂四个中文建议问题与底部自由输入；已问过的 chip 不再出现。追问走 Bridge `AgentFollowUpSession`：复用稳定前缀 + 冻结 snapshot，流式走 `AgentAuthorizedStreamingClient`（夹具下走既有 replay factory），历史只在 actor 内存，离开页面即弃。

**绕开 `FreeChatSession`：** 不构造、不调用该类型。上游 `persistTurn` → `PendingWriter.appendFollowup` 会写 `.followups.jsonl`，Core 不能改。Bridge 会话强制 `provider.apiKey = ""`，Bearer 只经 `authorize`；契约断言发送后不新增 `.followups.jsonl`。

结果缓存键为 `security.id` + 日历推得的最近已收盘交易日 + `coreSettings().provider.model` + `decisionStance`。命中不再 `load`、不再 `makeClient`。设置「清理缓存」调用 `AgentCacheMaintenance.clearUserCaches()`，删除 `Caches/FinanceAgent` 并清空内存缓存。`coreSettings().provider.apiKey` 保持空，留痕 Writer 仍收空 Key。未改 Core / 数据层 / `UITestMarketProvider`，未做 11。

用量验收事后按票 06 先例改写：已交付的是 Core 分层窗口叙述与阶段二前缀链；**几何表硬切 40 行未达成**（`renderKlineFeatureTable(frame)` 未传 `limit`，阶段一发出全窗约 120 行）。该缺口是上游规格未接线，不是本仓库漏做。见 `docs/ARCHITECTURE.md` 已知代价第 7 条。

`/implement --effort 4`（通用正确性、持久化/安全、缓存/用量、规格/范围；skill 第五席作第二名通用评审）。本会话是子代理，无法再起 workflow/子评审；按四轴自审 0 open 后提交。

实现方设备 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）。构建 `/tmp/finance-ticket10-build.xcresult` 为 `status=succeeded`、0 error。全量 `/tmp/finance-ticket10-full.xcresult`：总计 262 / 通过 259 / 跳过 3 / 失败 0。

独立验收由另一全新会话在同一设备执行。主调度直接重读结果包：构建 `/tmp/finance-ticket10-independent-build.xcresult` 为 `status=succeeded`、0 error；全量 `/tmp/finance-ticket10-independent-full.xcresult` 为总计 262、通过 259、跳过 3、失败 0、预期失败 0，`result=Passed`，设备与 UDID 一致。`Scripts/validate_project_identity.sh` 通过；`Scripts/verify_finance_agent_core_port.sh` 通过；`git rev-parse --short HEAD` = `ea34231` ≠ 09 基线 `28ab9f7`；`git diff 28ab9f7 -- Finance/DataSources Finance/Services Finance/Agent/Core` 为空；Views/Bridge 零引用 `FreeChatSession`。抽查内存缓存四键、设置清理挂钩、追问 `apiKey=""`，均与验收项一致。相对 09 验收基线 251 = +9 契约 +2 UI。
