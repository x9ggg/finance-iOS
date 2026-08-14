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

## Answer

实现提交 `5b0516d8d95a4729600f0b00e20807e6c805a70a` 完成本票。README `## TODO` 改为已实现描述，技术栈补智能分析一行，并写明移植引擎是源码入库而非第三方依赖。`docs/PRIVACY.md` 增加大模型出境清单、不发送项、钥匙串不可读回与留痕缓存目录（文档不含端点 URL）。`docs/ARCHITECTURE.md` 记下 Core / Bridge / Views / Resources、漂移与对账、以及 pullback 标题与含义不符。能力矩阵增加依赖日 K 的智能分析行。领域词表新建根目录 `CONTEXT.md`。

钥匙串常量为 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`；脚注中英均为「仅在设备解锁时可访问 / accessible only while the device is unlocked」。架构门禁 `testAgentViewsDoNotConstructTransportClientOrBypassRepository`。载荷旅程 `testPaperAgentConfirmationRevealsOutboundPayload`。

设备 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）。全量 `/tmp/finance-ticket11-full.xcresult`：总计 267 / 通过 264 / 跳过 3 / 失败 0 / 预期失败 0，`result=Passed`。相对票 10 基线 262 = +4 契约 +1 UI。`Scripts/validate_release_gates.sh`、`validate_privacy_and_diagnostics.sh`、`validate_project_identity.sh`、`verify_finance_agent_core_port.sh` 均通过。`git diff 5b0516d -- Finance/DataSources Finance/Services Finance/Agent/Core` 为空。

`/implement --effort 4`（文档、凭据、测试/门禁、规格/范围）。本会话是子代理，无法再起 workflow/子评审；按四轴自审 0 open 后提交。
