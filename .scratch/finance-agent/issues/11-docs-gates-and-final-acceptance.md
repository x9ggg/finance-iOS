# 11 — 收口：文档、无障碍、架构门禁与全量验收

**What to build:** 功能做完之后，仓库对自己的描述仍然是准确的。自述里的待办段落变成已实现的描述；隐私文档如实交代大模型服务商这条新的数据出境路径；架构文档记下 Agent 的三层结构与漂移风险；能力矩阵说明哪些数据源和市场支持这项能力；领域词表收录新术语，免得后面的贡献者各自发明同义词。同时把散在各票里容易漏掉的横向要求统一收一遍：无障碍标识、架构门禁、全量测试。

**Blocked by:** 01–10 全部。

**Status:** resolved

文档和门禁如果散在各功能票里，必然漏。上一轮改版用同样的方式收口。

- [x] 自述：待办段落改写为已实现描述；技术栈表补一行；授权说明到位
- [x] 自述：「不依赖第三方 SDK、CocoaPods 或 Swift Package」一句的加注仍然准确
- [x] 隐私文档新增大模型服务商一节：发送内容清单、不发送项、凭据存储与不可读回、留痕落缓存目录
- [x] 架构文档：Agent 的 Core / Bridge / Views 三层结构、移植来源、漂移风险与对账方式（目录隔离 + 黄金样本对拍）
- [x] 能力矩阵：Agent 作为一项能力，依赖 K 线能力，据此说明可用的数据源与市场
- [x] 仓库约定与领域词表收录：阶段一 / 阶段二、闸门、No-Plan、程序权威、逐棒几何、参考计划
- [x] 文档中显式记载**已知代价**：本副本与上游会漂移；Agent 的模型产出只有中文（与「所有新界面文案中英双语」的既有规则冲突，界面外壳仍双语）；官方 Anthropic 端点不可用；A 股一字板会被判为平盘且各比值为空；相当比例分析以 No-Plan 收场是设计意图
- [x] 文档中记载 **pullback 字段缺陷**（02 号票发现，见其 Comments）：上游取窗口**最旧**枢轴而非最近枢轴，导致回撤深度恒为窗口边缘值、棒数恒为窗口长度减一；该数值以「自最近极点回撤」为标题**渲染进送往模型的结构辅助块**，因此不只是死字段，而是一个**标题与含义不符的证据**。黄金对拍按上游口径生成，故对拍通过**不代表该字段正确**。修复归属上游，本仓库不得改 Core
- [x] 文档中记载 **几何表未截取 40 行**（10 号票发现，收口后补记）：`PromptAssembler` 未把 `limit` 传给 `renderKlineFeatureTable`，阶段一发出全窗约 120 行 × 16 列，约为规格预算的 3 倍。修复归属上游，本仓库不得改 Core。见 `docs/ARCHITECTURE.md` 已知代价第 7 条
- [x] **收紧钥匙串可访问性等级**：04/05 实现为 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，而设计裁决（见 spec「凭据存储」）是 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`。两者都带 `ThisDeviceOnly`，故「不同步 iCloud、不进备份」的承诺成立；但 Agent 的模型调用**全部由用户在前台发起**，不存在锁屏后台访问需求，因此更严的 `WhenUnlocked` 是零成本的严格改进。改常量并同步更新 Key 面板脚注文案，使二者继续一致
- [x] 无障碍审计：全部新增控件（入口胶囊、键盘、Key 面板、确认页、追问、折叠区）具备标签与稳定标识
- [x] 架构门禁断言：界面层不直接构造引擎的传输客户端、不自行拼接服务商地址、不绕过 Repository 取 K 线
- [x] **补一条旅程断言：点开「查看本次将发送的完整内容」并验证载荷可见。** 06 的功能存在且经单元验证（调真实 `PromptAssembler().buildStage1`），但 UI 测试从未点过该入口。这是隐私承诺的唯一活证据，必须有旅程覆盖
- [x] 全量测试通过，且记录测试总数与通过 / 跳过 / 失败分布
- [x] 确认本仓库数据层在整个功能实施过程中**无差异**

## Comments

- 2026-08-14 主调度规划：本票不就地拆分。它是全功能收口——文档、无障碍、门禁、钥匙串收紧、载荷旅程、全量验收必须一次交齐。不要回头重做 07–10 功能。
- `/implement --effort 4`，4 名评审：
  1. 文档：README TODO 改已实现、技术栈/授权加注、PRIVACY 出境清单、ARCHITECTURE 三层+漂移、CAPABILITY_MATRIX、领域词表、已知代价、**pullback 缺陷**
  2. 凭据：`kSecAttrAccessibleWhenUnlockedThisDeviceOnly` + Key 面板/设置脚注与常量一致；仍无明文读回
  3. 测试/门禁：架构断言（Views 不直接造 `LLMClient`、不拼服务商地址、不绕过 Repository）；**UI 旅程必须点开「查看本次将发送的完整内容」并断言载荷可见**；无障碍标识齐全；全量测试数字
  4. 规格与范围：数据层相对功能起点零差异；不改 Core 逻辑（含不修 pullback）；不启用 `FreeChatSession`
- 实现方必须先读：`spec.md` 的「需要更新的文档」+「决策沿革」+ Out of Scope、本票、`map.md`、01–10 Answer。随后读：`README.md`（`## TODO` 仍写着 Finance Agent 待办）、`docs/PRIVACY.md`、`docs/ARCHITECTURE.md`、`docs/CAPABILITY_MATRIX.md`、`docs/ACCEPTANCE.md`、`AGENTS.md` / `docs/agents/domain.md`（仓库没有根级 `CONTEXT.md`，词表可新建 `CONTEXT.md` 或写入架构/约定文档，但术语必须落地）、`FinanceTests/FinalAcceptanceTests.swift`、`AgentCredentialStore.swift`、`AgentAPIKeySheetView.swift`、`SmartAnalysisSettingsView.swift`、`AgentOutboundConfirmationView.swift`（`agent.confirm.view-payload`）、`FinanceLaunchUITests.swift`、`LICENSE` / `NOTICE`。
- 钥匙串：只改 Bridge 常量与脚注，不要动 Core。测试里若硬编码 `AfterFirstUnlockThisDeviceOnly` 必须同步。
- 载荷旅程：点 `agent.confirm.view-payload`，断言 `agent.confirm.payload` 可见且非空。这是隐私承诺的唯一活证据。
- 数据层零差异：相对功能实施前基线（至少相对 01 之后的 `Finance/DataSources/`、`Finance/Services/`）在整个 01–11 过程中无业务改动。`UITestMarketProvider` 也不得加长。
- 全量测试基线：iPhone 17 Pro，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`。Answer 必须写测试总数与通过/跳过/失败，以及实现 SHA。
- 2026-08-14 实现：本会话是子代理，无法再起 workflow/子评审；按四轴自审 0 open 后提交。钥匙串改为 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`，Key 面板与设置脚注改为「仅在设备解锁时可访问」。UI `testPaperAgentConfirmationRevealsOutboundPayload` 点 `agent.confirm.view-payload` 并断言 `agent.confirm.payload` 含 `[system]`。词表落地为根目录 `CONTEXT.md`。未改 Core / 数据层 / `UITestMarketProvider`，未启用 `FreeChatSession`。
- 2026-08-14 独立验收（另一会话，未改生产代码，不采信实现方自述数字，未复用 `/tmp/finance-ticket11-full.xcresult`）：
  - HEAD `85608e9dcfd9cc7a49ee6188110f93d88260d3fc`（票据）；实现 `5b0516d8d95a4729600f0b00e20807e6c805a70a` 是其祖先。10 基线 `e51008cded8a911beba70778f71375685cf12106` ≠ HEAD。开工时工作树干净。
  - 设备：iPhone 17 Pro，iOS 26.5（osBuild 23F77），UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`。未使用 iPad。
  - Debug 构建：`** BUILD SUCCEEDED **`，0 error / 0 warning。结果包 `/tmp/finance-ticket11-independent-build.xcresult`。`xcrun xcresulttool get build-results summary`：`status=succeeded`，`errorCount=0`。
  - 全量默认 `Finance` scheme 测试：`** TEST SUCCEEDED **`。结果包 `/tmp/finance-ticket11-independent-full.xcresult`（11:52 写入，非实现方 11:18 的 `/tmp/finance-ticket11-full.xcresult`）。`xcrun xcresulttool get test-results summary`：**总计 267 / 通过 264 / 跳过 3 / 失败 0 / 预期失败 0**，`result=Passed`。跳过项为既有三项：`testColdLaunchReportsInteractiveShellWithinOneSecond`、`testIPadUsesCenteredLimitedSingleColumnInLandscape`、`testLiveAshareTracerReachesNormalizedTencentSnapshot`。
  - 本票新增用例均 Passed：契约 `testAgentViewsDoNotConstructTransportClientOrBypassRepository`、`testAgentControlsExposeStableAccessibilityIdentifiers`、`testAgentGlossaryAndKnownCostsAreDocumented`、`testKeySheetAndSettingsFootnotesMatchWhenUnlockedAccessibility`；UI `testPaperAgentConfirmationRevealsOutboundPayload`（日志可见点了 `agent.confirm.view-payload`，148.413s 后 passed）。相对 10 验收基线 262 = +4 契约 +1 UI。
  - `Scripts/verify_finance_agent_core_port.sh` PASS（32 个 Core Swift + 两套 prompts）。`Scripts/validate_project_identity.sh` PASS。`Scripts/validate_release_gates.sh` PASS。`Scripts/validate_privacy_and_diagnostics.sh` PASS。
  - 本会话未改生产代码、未 commit、未 push。写本条 Comments 前工作树干净。

  逐条核对（落地物，非自述）：
  - 自述 TODO → 已实现：`README.md` 原 `## TODO` 改为 `## 智能分析（已实现）`；业务架构表补智能分析行；产品表面补入口/出境确认；工程结构补 `Agent/`。
  - 「不依赖第三方 SDK」加注：`README.md` 技术栈段「移植引擎以源码入库（`Finance/Agent/Core`），不是 CocoaPods / Swift Package 依赖」。技术栈表补「智能分析」一行。授权：`README.md`「授权与移植来源」+ `NOTICE`（「engine under Finance/Agent/Core」，不再写 to be added）。
  - 隐私出境：`docs/PRIVACY.md`「大模型服务商（智能分析）」含发送清单、不发送项、钥匙串不可读回、留痕缓存目录；文档无 `http://` / `https://` 端点。
  - 架构三层：`docs/ARCHITECTURE.md` Finance Agent 表 Core / Bridge / Views / Resources；漂移与黄金对拍；禁 Views 造 `LLMClient` / 拼地址 / 绕过 Repository。
  - 能力矩阵：`docs/CAPABILITY_MATRIX.md`「智能分析（Finance Agent）」依赖日 K，沪深/港/美有日 K 即可，无 K 线则 No-Plan。
  - 词表：根目录 `CONTEXT.md` 收录阶段一 / 阶段二 / 闸门 / No-Plan / 程序权威 / 逐棒几何 / 参考计划；`docs/agents/domain.md` 指向该文件。
  - 已知代价：`docs/ARCHITECTURE.md`「已知代价」1–6 + `README.md` 已知代价条：漂移、模型仅中文、官方 Anthropic 不可用、一字板平盘、No-Plan 是设计意图。
  - pullback 缺陷：`docs/ARCHITECTURE.md` 第 6 条 + `CONTEXT.md` 末条 + `README.md` 已知代价——取窗口最旧枢轴、深度为窗口边缘、棒数恒为窗长减一，「自最近极点回撤」写入送模正文；对拍通过不代表该字段正确。Core `MarketFeatures.pullbackMetrics` 仍用 `highs.last` / `lows.last`，未修。
  - 钥匙串：`AgentCredentialStore.save` 写 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`。脚注中英：「仅在设备解锁时可访问」/ `accessible only while the device is unlocked`（`AgentAPIKeySheetView`、`SmartAnalysisSettingsView`、`Localizable.xcstrings`）。生产文案与源码无「首次解锁后」。产品 API 仍是 `status` / `save` / `delete` / `authorize`，无明文读回。契约 `testPersistedKeyIsDeviceOnlyAndNotReturnedAsPlaintext` 断言存后属性；`testKeySheetAndSettingsFootnotesMatchWhenUnlockedAccessibility` 锁脚注与常量。
  - 无障碍：`testAgentControlsExposeStableAccessibilityIdentifiers` 覆盖胶囊/键盘/Key 面板/确认页/追问/折叠区 identifier 与 label。抽查 `AgentEntryButton` label「智能分析」、键盘 `agent.keypad.digit.*` / `clear` / `backspace`、确认页 `agent.confirm.view-payload`、追问 chip `accessibilityLabel`。
  - 架构门禁：`testAgentViewsDoNotConstructTransportClientOrBypassRepository` 禁 Views 含 `LLMClient(`、`/chat/completions`、服务商 host、`EastmoneyProvider(` / `TencentProvider(` / `YahooFinanceProvider(`、`HTTPClient.get`、`URLSession.shared`。生产取 K 线走 Bridge `AgentSnapshotLoader` → `RepositoryKlineQualityPipeline.fetchAndEvaluate(repository:)`；载荷 `AgentOutboundPayloadBuilder.preview` 调真实 `PromptAssembler().buildStage1`。
  - 载荷旅程：`testPaperAgentConfirmationRevealsOutboundPayload` 点 `agent.confirm.view-payload`，断言 `agent.confirm.payload` 存在且 label 含 `[system]`、非空。独立全量日志确认该 tap，用例 Passed。
  - 全量数字：见上，267 / 264 / 3 / 0。`docs/ACCEPTANCE.md` 记载实现方包路径，独立包另见本条。

  硬约束：
  1. `git diff e51008c -- Finance/DataSources Finance/Services Finance/Agent/Core` 为空（含工作区）。相对功能起点（首个 Agent 提交父 `f2bc177`）`Finance/DataSources` / `Finance/Services` 亦为空；该两树最后业务提交仍是 `8171db1`。
  2. `UITestMarketProvider` 相对 `e51008c` 零改动；日 K 仍 `min(count, 30)`；universe 仍 `000001` / `00700` / `AAPL`。
  3. `project.pbxproj` 相对 `e51008c` 零改动（本票只改已注册测试文件，无新 Swift）；`objectVersion = 55`。
  4. 钥匙串为 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`；脚注不再写「首次解锁后」。
  5. UI 旅程点了 `agent.confirm.view-payload` 并见到非空 `agent.confirm.payload`。
  6. 未改 Core 逻辑（含不修 pullback）；`Scripts/verify_finance_agent_core_port.sh` 通过。
  7. 未启用 `FreeChatSession`：Views / Bridge / Tests / UITests 零引用；类型仅存于 `Finance/Agent/Core/AI/FreeChatSession.swift`。

  判定：**PASS**。

  观察（不构成 FAIL）：载荷旅程在夹具下组装阶段一正文耗时 148s，仍在断言超时内通过。`docs/ACCEPTANCE.md` 写的是实现方 `/tmp/finance-ticket11-full.xcresult`；独立验收以本条两个 independent 包为准。
- 2026-08-14 主调度把关：HEAD `85608e9` ≠ `e51008c`；独立全量包数字与验收方一致；禁改目录无 diff；抽查钥匙串、载荷旅程、文档后收口。
- 2026-08-14 补记几何表未截取（票 10 账目更正）：收口后把该上游缺口写入 `docs/ARCHITECTURE.md` 已知代价第 7 条，以及 `CONTEXT.md` / `README.md`。本票清单补一条对应记载。不改 Core。

## Answer

实现提交 `5b0516d8d95a4729600f0b00e20807e6c805a70a` 完成本票。README `## TODO` 改为已实现描述，技术栈补智能分析一行，并写明移植引擎是源码入库而非第三方依赖。`docs/PRIVACY.md` 增加大模型出境清单、不发送项、钥匙串不可读回与留痕缓存目录（文档不含端点 URL）。`docs/ARCHITECTURE.md` 记下 Core / Bridge / Views / Resources、漂移与对账、pullback 标题与含义不符，以及几何表未截取 40 行（阶段一该块约为规格预算的 3 倍）。能力矩阵增加依赖日 K 的智能分析行。领域词表新建根目录 `CONTEXT.md`。

钥匙串常量为 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`；脚注中英均为「仅在设备解锁时可访问 / accessible only while the device is unlocked」。架构门禁 `testAgentViewsDoNotConstructTransportClientOrBypassRepository`。载荷旅程 `testPaperAgentConfirmationRevealsOutboundPayload`。

实现方设备 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）。全量 `/tmp/finance-ticket11-full.xcresult`：总计 267 / 通过 264 / 跳过 3 / 失败 0。

独立验收由另一全新会话在同一设备执行。主调度直接重读结果包：构建 `/tmp/finance-ticket11-independent-build.xcresult` 为 `status=succeeded`、0 error；全量 `/tmp/finance-ticket11-independent-full.xcresult` 为总计 267、通过 264、跳过 3、失败 0、预期失败 0，`result=Passed`，设备与 UDID 一致。`Scripts/validate_project_identity.sh` 通过；`Scripts/verify_finance_agent_core_port.sh` 通过；`git rev-parse --short HEAD` = `85608e9` ≠ 10 基线 `e51008c`；`git diff e51008c -- Finance/DataSources Finance/Services Finance/Agent/Core` 为空。抽查钥匙串 `WhenUnlockedThisDeviceOnly`、载荷旅程点开 `agent.confirm.view-payload`、README 已实现段与 pullback 文档，均与验收项一致。相对票 10 基线 262 = +4 契约 +1 UI。

`/implement --effort 4`（文档、凭据、测试/门禁、规格/范围）。本会话是子代理，无法再起 workflow/子评审；按四轴自审 0 open 后提交。
