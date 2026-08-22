# 02 — 结论投影：五查询合一为和类型

**What to build:** 回答"这次运行的结论是什么"只需要一次调用。结论投影提供单一纯函数，返回和类型：参考计划（含是否显示结论徽标）/ No-Plan 模型 / 本地完成。该结论作为分析页会话的只读属性暴露。对话页不再命令式调和多次查询的结果，No-Plan 卡与转发壳类型删除。审计值渲染不再重复存在两份。

**Blocked by:** 01 — 分析页会话（结论成为会话属性，接缝随会话落地）。

**Status:** resolved

- [x] 单一结论纯函数落地，返回参考计划 / No-Plan / 本地完成和类型
- [x] 结论作为会话只读属性暴露，View 改为对该和类型 switch 呈现
- [x] 两个纯转发呈现壳删除，View 的命令式调和逻辑删除
- [x] 同一成功守卫不再在投影内重复多处
- [x] 重复的审计值渲染提取为一份共用实现
- [x] 投影分支穷举单测：阶段一闸门等待/未知、安全闸门否决、成功、本地完成
- [x] 现有全部测试套件绿，产品呈现零变化

## Comments

**2026-08-22 实施记录（agent）**

- 新增 `AgentAnalysisConclusion` 和类型（`AgentOutcomeProjection.swift`）：`.referencePlan(result:showsBadge:)` / `.noPlan(card:result:)` / `.locallyCompleted(closedBarCount:)`，附 `isBadged` 计算属性（徽标事实由类型持有，消费侧不再重复推导）。单一纯函数 `AgentOutcomeProjection.conclusion(of:)` 一次调用回答整次运行的结论；成功守卫（succeeded 且无 errorMessage）从 `analysisResult`/`noPlan`/`showsConclusionBadge` 三处收敛为这一处，三者降为守卫以下的私有助手。`showsReferencePlan`（生产无调用点）删除，`isInconsistentPlan` 降私有。
- 会话：`analysisResult` / `noPlan` / `showsConclusion` 三个只读属性删除，代之以单一 `conclusion`；`showsFollowUp` 改为对该和类型 switch（badged 参考计划或 No-Plan 才开放追问，本地完成与失败关闭）。View 对 `session.conclusion` switch 呈现结果卡 / No-Plan 卡；徽标块经 `isBadged` 渲染（仍位于失败块之后，顺序不变）。
- 转发壳删除：`AgentNoPlanPresentation` 的六个纯转发静态方法（card / showsReferencePlan / showsConclusionBadge / diagnosis / rewrites / isInconsistentPlan）与 `AgentAnalysisResultPresentation.result(from:)` 删除；测试改直调 `AgentOutcomeProjection` / `conclusion(of:)`。
- 审计值渲染去重：新增 `Finance/Agent/Bridge/AgentAuditValueText.swift`，`AgentOutcomeProjection.auditValue` 与 `AgentBasisProjection.auditText` 的逐字重复实现合并为一份，null 拼写差异（"null" vs ""）留在调用点。
- 投影分支穷举单测（`FinanceAgentOrchestrationContractTests` 新增 7 例）：阶段一闸门等待/未知、安全闸门否决（叙事卡与 No-Plan 卡并存）、成功（含模型明确不下单的徽标结论）、不一致计划、本地完成、未封口运行无结论 + 技术路由源不可见。会话/合同测试同步迁移；KlineRouting 本地完成测试补 `session.conclusion == .locallyCompleted(closedBarCount:)` 断言。
- 评审（/code-review 两轴）后修复：View 两个 switch 分支重复的结果卡渲染提取为 `resultCard(_:)`；徽标模式重复（View / 会话 / 测试四处）收敛为 `isBadged`；两个呈现壳的过期头注释（"adapter from semantic outcomes"）改为如实描述仅持有本地化文案。
- 已知偏差（记录在案）：
  - 呈现壳**类型**（`AgentNoPlanPresentation` / `AgentAnalysisResultPresentation`）保留，因其持有本地化文案与格式化；被删的是纯转发层（spec 用户故事 8 的字面「壳类型」按转发语义执行，与 01 票「记录偏差」先例一致）。
  - `.noPlan` 携带 `result:`——分析冲突/安全否决时叙事卡与 No-Plan 卡并排渲染是既有产品行为，「呈现零变化」要求叙事半张留在和类型内。
  - `diagnosis` 与 `rewrites` 保持独立会话属性：二者是封口运行的伴随内容，失败封口的运行同样渲染（收进和类型会改变失败路径呈现）。
  - `locallyCompleted(closedBarCount:)` 的载荷生产 View 不读（等值断言用）；保留使分支可等值断言而非裸标记。
  - 干净成功的技术路由源（dataQuality / terminalFailure）投影为 `.referencePlan(nil, false)`：不渲染任何内容、关闭追问，与改前一致；维持「成功封口 ⇒ 结论非空」不变量。
  - 旧 `sealedPlanOutcome()` fixture 实为不一致计划（缺 trade 终局标记）；改为声明 `hasReferenceTradingPlan` + `terminal: trade` 后才真正代表干净成功，不一致计划覆盖移入专项分支测试。
- 测试证据：FinanceTests 309/309 绿（原 302 + 新增 7 例，含黄金对拍与 FinalAcceptance/架构门）；`./Scripts/validate_release_gates.sh` PASS；FinanceUITests 54 例执行 0 失败 3 例条件跳过（与 ACCEPTANCE.md 记载一致，评审修复前的树上全量跑），评审修复（结果卡 helper / isBadged，均为等价变换）后复跑 9 例分析与追问 UI 子集全绿。
