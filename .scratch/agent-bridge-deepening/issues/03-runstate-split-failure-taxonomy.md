# 03 — RunState 拆分与失败分类收敛

**What to build:** 运行状态 god 文件按职责拆成独立文件（失败分类学、进度与步骤、编排内部细节、设置就绪并入会话），AI 导航与评审可按概念定位。失败分类从两层映射收敛为：中间分类类型保留（质量管线 outcome 仍携带）但降为 Bridge internal，完整映射收进分类文件一处。编排收尾不再用字符串嗅探判定取消/失败，改用类型化状态——使"文案与恢复从不依赖子串猜测"的声明名副其实。

**Blocked by:** 01 — 分析页会话（拆分边界随会话落地而清晰）。

**Status:** resolved

- [x] 文件拆分完成：纯移动 + 机械改名，每步独立提交，历史可追踪
- [x] 中间失败分类类型降为 Bridge internal，映射集中一处，消费侧不感知中间层
- [x] 编排收尾的字符串状态判定替换为类型化状态，取消/失败路径行为不变
- [x] 合同测试锁定：文案码、恢复语义、No-Plan 机器码均不变
- [x] 现有全部测试套件绿

## Comments

**2026-08-22 实施记录（agent）**

- 文件拆分（四步各自独立提交，逐字移动 + 提交信息注明来源概念，评审以排序比对验证零漂移）：`AgentAnalysisRunState.swift`（825 行 god 文件，本票开工时 612 行）拆为 —— ① `AgentAnalysisProgress.swift`（五步枚举、StepState/StepDetail/StepStatus、PipelineProgress）；② `AgentAnalysisRunSession.swift`（RetryBoundary、RetryArtifacts、Stage2RetryClient、Visit 纪律 actor、AgentAnalysisResult）；③ `AgentAnalysisFailure.swift`（category/reason/recovery 三枚举 + 失败值类型与构造工厂）；④ `AgentModelServiceReadiness` 与 `AgentConfigurationRecovery` 并入 `AgentAnalysisPageSession.swift`（其仅剩调用方所在）。原文件删除。
- 失败分类收敛：完整映射（原始错误 / 诊断文本 / 质量管线携带的分类 → 分析、追问、外发确认三个失败词表）以 `extension` 形式全部收进 `AgentBridgeFailureClassification.swift` 一处；文件头声明单一映射属主。中间分类类型保留（`RepositoryKlineFetchFacts.failureClassification` 仍由质量管线产出，票面明示），但消费侧不再触碰：`AgentFollowUpFailure.classify` 的映射体迁入分类文件；追问会话的取消归一改走 `AgentBridgeFailureClassifier.isCancellation(error)`；外发预览的错误路径改走 `outboundTechnicalFailure(for:)`（`AgentSnapshotLoader` 内的分类 switch 删除）。全库 grep 验证：中间层仅分类文件（机器）与质量管线（生产者）出现。
- 类型化收尾：新增 `AgentBridgeSealedFailureClassification` / `AgentBridgeSealedFailureDisposition`（无 cancelled case）与 `classify(sealedMessage:)`、`sealedDisposition(for:)`；`AgentAnalysisFailure.model(message:boundary:)` 改走密封路径，取消在消息映射中不可表达——编排收尾（seal 的 terminalStatus 判定、stageNFailed 事件的失败语义）只在类型化终态上裁定取消/失败。旧 `classify(message:)`（可返回 cancelled 的宽面签名）删除，错误兜底经 `generalized` 拓宽复用密封实现。新增合同测试 `testSealedFailureMessagesNeverReinterpretCancellation`：对抗性取消样式文本（"已取消"、user_cancelled、HTTP 499 等）保持普通失败文案与恢复语义，且 503/额度文本仍正确细化恢复动作。
- 评审（/code-review 两轴）后修复：`disposition(for:)` 的非取消分支改经 `sealedDisposition(for:).generalized` 委托，HTTP 状态表单一源（消除镜像副本）；`outboundTechnicalFailure` 守卫后不可达的 `.cancelled` 臂删除；readiness 并入会话文件处的漏行修正。
- 已知偏差（记录在案）：
  - 票面「编排收尾字符串状态判定」的字面现场（View 比较 `terminalStatus?.rawValue == "cancelled"`）已在 01 票返工（8552173）中随编排收进会话改为枚举比较；本票交付的是其类型级收口（密封分类使消息路径无法表达取消），两票合力使票面声明成立。
  - 「降为 Bridge internal」为约定级而非访问级：单 app target 下 Swift 无法表达模块内子可见性；以文件属主 + 头注释 + 消费侧 grep 审计落实。
  - 密封分类/处置两枚举与全量枚举的 case 列表（减 cancelled）需同步演进，`generalized` 拓宽与 `disposition` 委托已把唯一有逻辑的 HTTP 状态表收敛为单一源。
- 测试证据：开工基线 FinanceTests 全绿；四步拆分与收敛、密封各提交点 FinanceTests 全绿。`./Scripts/validate_release_gates.sh` PASS；`xcodebuild build` SUCCEEDED；评审修复前全量 `xcodebuild test`（iPhone 17 Pro）：FinanceTests 310 例（309 + 新增 1）0 失败、FinanceUITests 54 例执行 0 失败 3 例条件跳过（与 ACCEPTANCE.md 记载一致）。评审修复（等价变换：状态表委托、不可达臂删除、空行）后复跑 FinanceTests 310 全绿 + 6 例分析与失败路径 UI 子集（管线五步、追问网络/认证/不可恢复三路径、外发载荷、空 K 线禁用追问）全绿；子集首跑遇模拟器 xctrunner「preflight Busy」启动故障（非断言失败），重启模拟器后复跑通过。收口：最终提交树（74dc6ee）再跑全量 `xcodebuild test`——FinanceUITests 54 例执行 0 失败 3 例条件跳过、单测全绿、无新增编译警告，验收标准 5 在最终树上闭环。

**2026-08-23 复审修复（agent，第三轮 /code-review 后，等价变换）**

- `disposition(for:)` 的九臂重复委托收敛：新增 `AgentBridgeFailureClassification.sealed` 收窄属性（`generalized` 拓宽的镜像，cancelled → nil），`disposition` 对非取消分类只做一次 `sealedDisposition(for:).generalized` 委托；逐 case 映射不变，行为等价。
- 死代码删除：`AgentAnalysisRetryBoundary.step`（随拆分迁入但全库零调用点）。
- 多类型文件的导航注释：`AgentAnalysisRunSession.swift` 文件头注明随拆分聚居的五个类型及理由；`AgentAnalysisPageSession.swift` 的 readiness 段加 MARK 与属主说明。
- 测试证据：FinanceTests 317/317 绿（含 `testSealedFailureMessagesNeverReinterpretCancellation` 与处置合同）；发布门 PASS。

