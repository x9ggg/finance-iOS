# 04 — 3×3 指标摘要与几何特征标签

**What to build:** 用户在模型完成前就能从页面读到当前算法真正使用的确定性事实：3×3 数值摘要、结构特征标签和非阻断质量提示。模型结论完成后这些依据继续保留，详细分析依据也仍可展开审计。

**Blocked by:** 08 — 01–03 审查修复门禁（执行顺序前置）.

**Status:** resolved

## Comments

- 2026-08-14 implementation claimed from baseline `b590030`; implementation handoff is included in the ticket 04 commit. Independent acceptance remains pending.

- 2026-08-14 acceptance-finding fix handoff: absolute EMA20/ATR14 values now use the established market price formatter while unavailable/nonfinite values remain unavailable; feature tags expose stable per-tag accessibility identifiers. Added a fixture-driven UI journey covering all 3×3 metric identifiers, five tag identifiers, bounded summary width, and summary/tag persistence before and after completion. Focused verification passed: `FinanceAgentDeterministicSummaryTests` 3/3 and `FinanceLaunchUITests/testDeterministicSummaryIdentifiersStayVisibleBeforeAndAfterCompletion` 1/1 on iPhone Air (iOS 26.5). Independent acceptance remains pending; this handoff does not resolve the ticket.

## Answer

Resolved on 2026-08-14. Implementation commits `671da9cfc693529206dc67b6dcef414c6cc8999e` and `eb4b5eb218d3c9946e1f2e59bfe83cf08324d35e` provide the frozen-snapshot 3×3 summary, existing-feature tags, unavailable-value rendering, diagnostics, persistence, and accessibility identifiers without changing Core or market-data boundaries.

Independent read-only acceptance: **PASS, 0 open findings**. On iPhone Air (iOS 26.5; `C3415024-7575-481B-93EB-D1723775456F`), the focused summary suite succeeded (the Xcode result bundle has the known 0-node summary issue) and `FinanceLaunchUITests/testDeterministicSummaryIdentifiersStayVisibleBeforeAndAfterCompletion` passed 1/1. Results: `/tmp/finance-refresh-ticket04-independent-unit-eb4b5eb-1786720357.xcresult`, `/tmp/finance-refresh-ticket04-independent-ui-eb4b5eb-1786720408.xcresult`. `Finance/Resources/Localizable.xcstrings` was not changed by either candidate and remains SHA-256 `6098283a1390cce4eafdc92487c8f026084434d5b80a9d532677de1382911ca6`.

- [x] 本地特征步骤完成后显示 3×3 数值摘要，数据全部来自本次冻结 AnalysisSnapshot 和现有确定性特征。
- [x] 第一行依次显示现价、EMA20、ATR14。
- [x] 第二行依次显示最近可用且最多 40 棒区间的高点、低点和收盘分位。
- [x] 第三行依次显示区间宽度÷ATR、距上沿 ATR、距下沿 ATR。
- [x] 收盘分位和 ATR 相对指标复用现有 SimpleMarketFeatures 定义，不在 Views 发明第二套算法。
- [x] 预热不足或非有限的指标显示为不可用，不得显示为零。
- [x] 价格、百分比、比率和涨跌颜色遵循应用既有数字格式及用户配置的红绿约定。
- [x] 标签区展示区位、波段结构、H/L 计数候选、铁丝网候选以及近期突破/回测/失败事件。
- [x] 不重新引入 MA5、MA20、MA60、年化波动或量比等已废弃的设计示例指标。
- [x] 非阻断质量诊断显示在摘要附近，视觉上可见但不压过阶段结论。
- [x] 管线、摘要和标签在分析完成后继续保留，结论、参考计划或 No-Plan 追加在其下方。
- [x] 既有详细分析依据仍可展开，宽表继续只在自身容器横向滚动，页面本身不横向扩张。
- [x] Dynamic Type 下数值与标签能合理换行，不遮挡、不截断关键语义。
- [x] 定向单元测试覆盖九项映射、不可用值和标签来源；UI 旅程覆盖布局宽度及分析前后持续可见。
