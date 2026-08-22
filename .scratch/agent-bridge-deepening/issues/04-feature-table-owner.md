# 04 — 特征表属主：统一分析依据口径

**What to build:** 逐棒几何表与"分析依据"在 Bridge 侧拥有单一属主：模型提示侧与展示侧共用同一口径来源。这是纯结构性预置——为未来上游修复（40 行截取缺失、回撤缺陷字段）提供单一落点，本票自身零行为变化：不做 Bridge 侧截取，不改黄金对拍口径，缺陷修复仍归上游。

**Blocked by:** None — can start immediately（与 01–03 完全独立）。

**Status:** resolved

- [x] Bridge 侧特征表单一属主落地，模型侧与展示侧均从属主取数
- [x] 已知缺陷字段（自最近极点回撤）的口径与标注集中在属主一处
- [x] 零行为变化：黄金对拍、合同测试、UI 呈现全部不变
- [x] 属主单测：截取口径、缺陷字段标注的位置各有一处权威定义

## Comments

**2026-08-23 实施记录（agent）**

- 属主落地：新增 `Finance/Agent/Bridge/AgentBasisCaliber.swift`（头注释声明单一属主角色与「镜像冻结 Core、绝不在 Bridge 侧纠错」纪律）。内容——① 逐棒几何表口径：`structureWindowBars = 40`（结构块窗口唯一常量）+ `promptGeometryRows`（模型提示侧口径的权威定义：镜像 Core `PromptAssembler` 未传 `limit` 的现状缺陷，FA_desktop#17）+ `disclosureGeometryRows`（展示侧 = 模型侧实收口径的镜像，非独立窗口）；② 模型侧 K 线数据表：`modelKlineTable`（追问消息附表，全窗不截取）；③ 结构辅助特征：`structureFeatures`（共享结构窗）；④ 缺陷字段标注：`AgentBasisKnownDefectField`（`pullbackFromRecentExtreme`，`factKind` 映射 + `upstreamIssue` = FA_desktop#18）与 `pullbackFact`（行构造经标注的 factKind 路由，标注与投影事实无法漂移）。
- 消费侧改走属主（均为等价替换）：`AgentBasisProjection`（几何行、结构特征、pullback 行）、`AgentDeterministicSummary`（prefix 窗与 lookback 改用属主常量）、`AgentFollowUpSession`（追问 K 线表）。结构门验证：Bridge 与 Views 内 `computeKlineGeometryFeatures` / `renderKlineTable` / `computeSimpleMarketFeatures` 仅属主一个调用点。
- 属主单测（新增 `FinanceTests/FinanceAgentBasisCaliberTests.swift`，7 例）：截取口径（40 常量、全窗镜像逐 seq 对拍、展示=模型镜像、短窗无额外截取）、K 线表全窗口径、结构窗与 Core 默认 lookback 对拍、缺陷标注单一权威定义（allCases、factKind 映射、上游跟踪号）、pullback 行值原样透传且为披露侧唯一构造点、单一属主结构门（源扫描，沿用 FinalAcceptanceTests 架构门先例）。工程注记：FinanceTests target 为显式文件引用（Agent 各目录是文件系统同步组），新测试文件需手工登记 pbxproj——首跑 `-only-testing` 空转（0 例假绿）即由此暴露，登记后复跑为实跑。
- 零行为变化证据：FinanceTests 317/317 绿（开工基线 310 + 新增 7；含黄金对拍、basis 披露、确定性摘要、追问缓存、全部合同测试），评审修复后复跑 317/317 绿；`./Scripts/validate_release_gates.sh` PASS；UI 子集 `testAgentConversationBasisDisclosureExpandsAndScrollsWideTableInsideContainer` + `testAgentAccessibilityTextSizeKeepsNoPlanAndBasisInsideWindow` 2/2 绿（首跑遇 03 票已记录的模拟器 xctrunner「preflight Busy」启动故障，非断言失败，重启模拟器后通过）。
- 评审（/code-review 两轴）后修复：`pullbackFact` 行 kind 改经 `AgentBasisKnownDefectField.factKind` 路由（原为注释级关联）；测试内重复的 Core 入口 token 数组提取为单一常量；CONTEXT.md / ARCHITECTURE.md / 属主头注释的落点表述改为如实口径（送往模型的表由冻结 Core 组装，属主持口径定义与 Bridge 侧取数点）。保留项（有意决策）：`disclosureGeometryRows` 的单行转发是「展示镜像模型」策略的具名分歧点，非 Middle Man；镜像断言（对拍属主输出与被包装 Core 调用）是「零行为变化」票面的本意。
- 已知偏差（记录在案）：
  - 「模型侧…从属主取数」的模型侧字面现场：阶段一/二提示词的两张表由冻结 Core `PromptAssembler` 组装（Out of Scope：Core 任何逻辑改动），属主实际统一的是口径权威定义 + 全部 Bridge 侧模型相关取数点（追问消息 K 线表）。上游修复落地时，本仓库侧改动收敛在属主 `promptGeometryRows` 一处（传 `limit: structureWindowBars` 即可，展示侧随动）。
  - 展示侧 K 线表（`AgentBasisProjection.klineTable`）保持类型化投影直构：列集与格式属展示数据，行集 = 全窗与模型侧一致；截取缺陷仅在几何表，未为无策略内容的行集加转发（避免制造 Middle Man）。
