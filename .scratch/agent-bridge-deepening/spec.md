# Spec: Agent Bridge 深化 — 分析页会话与结论投影

Status: ready-for-agent
Labels: ready-for-agent
Date: 2026-08-22

## Problem Statement

Finance Agent 的分析页已经功能完备，但运行编排复杂度全部堆在 SwiftUI View 层：对话页 View 持有约 29 个 `@State`，消费一个 12 参数的运行器闭包包，自己维护世代/令牌纪律（且同时存在两套并行的一致性机制），验收测试甚至以读取 View 源码文本来断言规约。回答"这次运行的结论是什么"需要五次投影查询加 View 层命令式调和，阶段二原始 JSON 泄漏到 View 仅作透传。运行状态文件是 825 行、8 种职责的 god 文件，失败分类经过两层映射，编排收尾处仍有与文件自身注释相矛盾的字符串状态嗅探。结果是：分析页行为只能靠 UI 测试覆盖，改动局部性差，页面级会话规则（进页新建、离页即弃）靠评审纪律而非类型边界保证。

## Solution

把运行编排从 View 收进 Bridge 层的一个深模块——分析页会话（`@Observable`），View 只做呈现；把五次结论查询坍缩为一个结论和类型，让非法状态组合不可表达；拆分 god 文件并收敛失败分类；为逐棒几何表建立单一 Bridge 侧属主。行为零变化：所有现有合同测试、黄金对拍、验收测试保持绿，新增会话级单测替代"读源码"断言。

## User Stories

1. As a 维护者, I want 运行编排（启动/重试/追问/取消/设置恢复）集中在一个 Bridge 层会话对象, so that 我不需要在 920 行 View 的三处回调里核对世代/令牌纪律。
2. As a 维护者, I want View 只消费会话的只读状态（进度、结论、流式标志、分析依据、追问轮次）, so that 呈现逻辑与运行逻辑可以各自独立演进。
3. As a 维护者, I want 世代与取消纪律只有一套机制（actor 内）, so that 并发交错场景只需在一个地方推理和测试。
4. As a 测试编写者, I want 通过构造注入重放客户端直接驱动会话的 start→retry→followUp→cancel 序列, so that 我能用单元测试覆盖以前只有 UI 测试能触达的路径。
5. As a 测试编写者, I want 验收测试断言行为而非 View 源码文本, so that 重构不再误伤验收、验收不再误绑实现。
6. As a 维护者, I want 用一个结论和类型（参考计划 / No-Plan / 本地完成）回答"这次运行的结论", so that 结论语义的分支穷举集中在一个纯函数里。
7. As a 维护者, I want 阶段二原始 JSON 完全留在 Bridge 内部, so that View 不再透传与呈现无关的数据。
8. As a 维护者, I want 删除纯转发的呈现壳类型, so that 理解一个概念不需要在 Views 与 Bridge 之间来回跳。
9. As a 维护者, I want 失败分类只有一处映射、中间层不暴露给消费侧, so that 文案码与恢复语义的变更只改一个文件。
10. As a 维护者, I want 编排收尾用类型化状态而非字符串嗅探判定取消/失败, so that 文件头声明的"从不依赖子串猜测"名副其实。
11. As a 维护者, I want god 文件按职责拆成独立文件, so that AI 导航与人工评审都能按概念定位。
12. As a 维护者, I want 逐棒几何表与"分析依据"口径有单一 Bridge 属主, so that 未来上游修复（40 行截取、回撤缺陷字段）落地时只改一处。
13. As a 用户, I want 以上全部重构零行为变化, so that 分析页、No-Plan 卡、追问流程的表现与重构前完全一致。
14. As a 维护者, I want 每个候选独立提交, so that 任意一步可回滚、可审查。

## Implementation Decisions

- **顺序**：页会话 → 结论投影 → RunState 拆分与失败分类收敛 → 特征表属主。前一步是后一步的杠杆点：结论成为会话的只读属性；拆分边界随会话落地而清晰。
- **分析页会话**：Bridge 层 `@Observable` 对象（部署目标 iOS 17 已确认）。窄接口：`start` / `retry` / `sendFollowUp` / `cancel` 动作 + 只读状态；load、makeClient 等闭包仅在构造时注入。现有 12 参数运行器签名退役，编排体吸收进会话；现有合同测试的 7 处运行器调用迁移到会话接口。
- **并发**：世代/取消统一收进现有运行会话 actor；View 侧世代计数与页面任务生命周期类型删除。`@Observable` 会话在主线程读 actor 的不可变快照。
- **阶段二原始 JSON**：唯一消费者是投影的改写对比函数，留痕不读它——完全收进会话内部，不留只读出口。
- **结论投影**：单一 `conclusion` 纯函数返回和类型（参考计划 + 徽标标志 / No-Plan 模型 / 本地完成）。删除两个转发壳。顺带提取两处逐字重复的审计值渲染。
- **失败分类**：中间分类类型保留（质量管线 outcome 仍携带），但降为 Bridge internal，映射收进分类文件一处；编排收尾的字符串状态判定换为类型化状态。此两项与文件拆分分开提交。
- **文件拆分**：失败分类、进度/步骤、编排各自成文件；设置就绪并入会话文件。纯移动 + 机械改名，Core 冻结规则不受影响。
- **特征表属主**：只统一模型侧与展示侧的口径，零行为变化。不在 Bridge 侧补做 40 行截取——该缺陷修复归上游（见 CONTEXT.md 已知缺陷记录与 docs/ARCHITECTURE.md 已知代价），黄金对拍不动。

## Testing Decisions

- 好的测试只测外部行为：通过会话公开接口与结论投影纯函数断言可观察结果（状态、文案码、结论分支），不测内部回调顺序或私有类型。
- **唯一新接缝**：会话构造注入（load / makeClient 闭包）+ 公开动作与只读状态——取代 12 参数闭包包。不新增其他接缝。
- 新增会话单测：start→retry→followUp→cancel 全序列、世代交错（陈旧回调不落地）、设置恢复路径。
- 迁移：现有合同测试与重放客户端全部改走会话接口；验收测试中读取 View 源码文本的断言，先提取其守护的规约，再改写为等价的会话行为断言（删断言不得降低覆盖）。
- Prior art：FollowUpCacheTests 对运行器的直调式合同测试、OrchestrationContractTests 的 fixture 驱动、GoldenParityTests 的黄金对拍、ReplayStreamingClient/UITestFixtures 的重放客户端。
- 全程门槛：每个候选提交前，现有全部测试套件绿。

## Out of Scope

- Core 的任何逻辑改动（冻结）。
- Bridge 侧替上游修复逐棒几何表 40 行截取、回撤缺陷字段（ticket 10 / 已知代价 §122）——只建属主，不改行为。
- 产品行为、文案、UI 布局的任何变化。
- 数据层（Repository / Provider）结构。
- 追问缓存、预算等既有功能语义调整。

## Further Notes

- 本 spec 来自 2026-08-22 架构评审（improve-codebase-architecture 扫描）+ 两轮拷问定案，候选完整报告曾生成于系统临时目录（不入库）。
- 实施时如需拆票，用 `/to-tickets` 依本文档生成，顺序即依赖关系。
