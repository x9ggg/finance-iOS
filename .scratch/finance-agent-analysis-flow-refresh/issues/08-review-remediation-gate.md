# 08 — 01–03 审查修复门禁（执行顺序前置）

**What to build:** 修复 01–03 独立复审发现的规格和仓库标准缺口，再允许 04–07 继续。重点是让包含可恢复乱序/重复时间戳的 K 线先完成规范排序与确定性去重后继续分析，补足离页取消证据，并把五态颜色、类型化进度详情、动态页头断言、本地化和 issue tracker 指针恢复到已批准契约。

**Blocked by:** 03 — 沉浸式五步分析目的页.

**Blocks:** 04, 05, 06.

**Status:** resolved

- [x] Bridge 在统计可用棒数量前完成确定性的时间排序与重复时间戳处理；不得修改 `Finance/Agent/Core` 的算法或弱化其安全闸门。
- [x] 乱序和重复时间戳的问题码与中文解释继续可观察，但只要规范化后仍有可用已收盘 K 线，就不得把整批数据伪装成“零可用棒”。
- [x] 重复时间戳采用单一、可测试且有注释的确定性保留规则；排序、去重、形成中头棒剔除和 OHLC 净化完成后再计算实际根数。
- [x] 规范化后 ≥20 根继续阶段一；1–19 根显示本地“部分完成”并以零模型调用跳过两阶段；0 根才是技术失败。
- [x] Bridge 级测试覆盖乱序恢复、重复恢复、恢复后 ≥20 根进入模型、恢复后 1–19 根跳过模型，以及问题码仍保留；删除或改写把可恢复乱序/重复断言为整批失败的旧测试。
- [x] 管线 `inProgress`、`completed`、`failed` 使用互相可区分的设计令牌；进行中为蓝色、完成为绿色、失败为红色，waiting/skipped 保持低强调，且不能只靠颜色传达状态。
- [x] 为状态色映射增加可稳定断言的展示语义测试或视觉证据，避免只验证无障碍文字而遗漏颜色回归。
- [x] `AgentAnalysisPipelineStepStatus` 不再用自由字符串同时承载根数、“部分完成”“建议观望”和失败控制语义；改为 enum/关联值等类型化 detail，由展示层负责本地化格式化。
- [x] 分析 runner 退掉未使用的 `security`、`now`、`cache` 参数与误导性的 `Cached` 命名；确需保留的留痕/用户清理能力应与跨页面结果恢复明确分离，不删除分析留痕清理。
- [x] 离页取消测试与旧 generation 防写回测试分开：前者必须证明基础分析/追问的任务与 `CancelToken` 被取消，取消后不再发生下一阶段模型调用或晚到流式写回；后者继续证明旧 generation 不能写回新会话。
- [x] 动态页头 UI 测试分别断言真实市场、代码和当前模型三项同时存在，不得使用“代码或模型任一存在”即可通过的条件。
- [x] 01–03 新增并会在 UI 展示的配置失败、K 线失败和状态文案均具有现有中英文资源；英文 fixture 不得回退为中文 chrome。
- [x] 为 `.scratch/finance-agent-analysis-flow-refresh/` 补充 `map.md`，并让已 resolved 的 01–03 `## Answer` 包含符合 `docs/agents/issue-tracker.md` 的 map 上下文指针；08 验收通过后也按同一规则记录 Answer。
- [x] 不覆盖、格式化或整体暂存用户未提交的 `Finance/Resources/Localizable.xcstrings`；只允许以最小 hunk 加入本票确需的翻译，并在提交前核对用户 key 仍存在。
- [x] 定向验收至少覆盖 `FinanceAgentKlineQualityContractTests`、`FinanceAgentKlineRoutingContractTests`、`FinanceAgentFollowUpCacheTests` 和相关 Agent UI 旅程；本票不得运行默认离线全量套件。
- [x] 独立只读验收 agent 确认以上行为、Core/Repository/Provider 边界和用户工作区保护后，才将本票标为 `resolved` 并放行 04。

## Comments

- 2026-08-14 独立验收（`ticket_08_verify`，全新只读 agent；不采信实现 agent 测试数字，未修改文件）通过。最终修复实现为 `740486febfff9d52cfecca52753aa8adde17737f`、`99bf546`。
- 设备：iPhone Air，iOS 26.5（23F77），UDID `C3415024-7575-481B-93EB-D1723775456F`。
- 新结果包：`/tmp/finance-refresh-ticket08-reverify-unit-1.xcresult`、`/tmp/finance-refresh-ticket08-reverify-ui-1.xcresult`；定向测试总计 **100 / 通过 100 / 失败 0 / 跳过 0 / 预期失败 0**。
- 独立验收覆盖 K 线规范化与 20 根路由、五态颜色展示语义、类型化 detail、runner 清理边界、真实 `onDisappear` 取消及晚到流式写回阻断、市场/代码/模型分别断言、英文失败资源、12 根 partial UI 旅程、架构门禁和 Core/Repository/Provider 边界。
- 工作区保护通过：当前仅有用户 `Finance/Resources/Localizable.xcstrings` 改动；用户 `%@: %@ → %@`、`"0"` 及其它原有 hunk 保留，当前 SHA-256 为 `6098283a1390cce4eafdc92487c8f026084434d5b80a9d532677de1382911ca6`。实现提交仅含本票必需的 5 个英文资源 key，无用户 key 或无关 stale metadata。
- 未运行默认离线 Finance 全量测试，未运行 `FinanceLiveTests` 或任何 live Provider 测试；未 push、未创建 PR。
- 2026-08-14 标准复审跟进修复 `848c16413204771b7a7064dfd6c5ef358d57c66d`：页面任务生命周期协调移至 Views；删除已退役的跨页结果缓存抽象并保留真实 trace 清理；K 线映射改为消费私有类型化 canonicalization 结果。
- 标准复审独立验收（`ticket08_standards_verify`，全新只读 agent）通过，无 P1/P2/P3。新结果包：`/tmp/finance-ticket08-independent-unit-848c164-run2.xcresult`、`/tmp/finance-ticket08-independent-ui-848c164-run2.xcresult`；定向测试总计 **58 / 通过 58 / 失败 0 / 跳过 0 / 预期失败 0**。用户本地化文件 SHA-256 保持 `6098283a1390cce4eafdc92487c8f026084434d5b80a9d532677de1382911ca6`。

## Answer

票 08 的审查修复门禁已通过。Bridge 先完成确定性规范化再计数，乱序/重复问题保持可观察且可恢复数据继续按 20 根边界路由；管线状态色和 detail 已类型化；分析留痕与用户清理能力保留且不恢复跨页结果；真实页面离开会取消任务并阻止后续模型调用和晚到流式写回；页头、英文资源、partial UI 旅程和 tracker 上下文均已补齐。未修改 Core 算法、安全闸门、Provider 路由或 Repository 缓存策略。

实现 SHA：`740486febfff9d52cfecca52753aa8adde17737f`、`99bf546`；标准复审跟进：`848c16413204771b7a7064dfd6c5ef358d57c66d`
独立定向验收：PASS（原门禁 100/100；标准复审跟进 58/58）

Map context: [map.md#ticket-08](../map.md#ticket-08)
