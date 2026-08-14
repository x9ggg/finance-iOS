# 04 — 3×3 指标摘要与几何特征标签

**What to build:** 用户在模型完成前就能从页面读到当前算法真正使用的确定性事实：3×3 数值摘要、结构特征标签和非阻断质量提示。模型结论完成后这些依据继续保留，详细分析依据也仍可展开审计。

**Blocked by:** 08 — 01–03 审查修复门禁（执行顺序前置）.

**Status:** claimed

## Comments

- 2026-08-14 implementation claimed from baseline `b590030`; implementation handoff is included in the ticket 04 commit. Independent acceptance remains pending.

- 2026-08-14 acceptance-finding fix handoff: absolute EMA20/ATR14 values now use the established market price formatter while unavailable/nonfinite values remain unavailable; feature tags expose stable per-tag accessibility identifiers. Added a fixture-driven UI journey covering all 3×3 metric identifiers, five tag identifiers, bounded summary width, and summary/tag persistence before and after completion. Focused verification passed: `FinanceAgentDeterministicSummaryTests` 3/3 and `FinanceLaunchUITests/testDeterministicSummaryIdentifiersStayVisibleBeforeAndAfterCompletion` 1/1 on iPhone Air (iOS 26.5). Independent acceptance remains pending; this handoff does not resolve the ticket.

- [ ] 本地特征步骤完成后显示 3×3 数值摘要，数据全部来自本次冻结 AnalysisSnapshot 和现有确定性特征。
- [ ] 第一行依次显示现价、EMA20、ATR14。
- [ ] 第二行依次显示最近可用且最多 40 棒区间的高点、低点和收盘分位。
- [ ] 第三行依次显示区间宽度÷ATR、距上沿 ATR、距下沿 ATR。
- [ ] 收盘分位和 ATR 相对指标复用现有 SimpleMarketFeatures 定义，不在 Views 发明第二套算法。
- [ ] 预热不足或非有限的指标显示为不可用，不得显示为零。
- [ ] 价格、百分比、比率和涨跌颜色遵循应用既有数字格式及用户配置的红绿约定。
- [ ] 标签区展示区位、波段结构、H/L 计数候选、铁丝网候选以及近期突破/回测/失败事件。
- [ ] 不重新引入 MA5、MA20、MA60、年化波动或量比等已废弃的设计示例指标。
- [ ] 非阻断质量诊断显示在摘要附近，视觉上可见但不压过阶段结论。
- [ ] 管线、摘要和标签在分析完成后继续保留，结论、参考计划或 No-Plan 追加在其下方。
- [ ] 既有详细分析依据仍可展开，宽表继续只在自身容器横向滚动，页面本身不横向扩张。
- [ ] Dynamic Type 下数值与标签能合理换行，不遮挡、不截断关键语义。
- [ ] 定向单元测试覆盖九项映射、不可用值和标签来源；UI 旅程覆盖布局宽度及分析前后持续可见。
