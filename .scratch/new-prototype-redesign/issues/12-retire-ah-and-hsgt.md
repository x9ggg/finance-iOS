# 12 — 按原型下线 AH 比价与沪深港通

**What to build:** 原型没有绘制 AH 比价页，也没有绘制沪深港通资金卡。按「原型即规格」，这两项能力的用户入口下线：AH 比价页整体移除，涨跌统计页里的沪深港通卡移除。数据层的对应能力**保留不动**，以便日后恢复只需重建界面。

**Blocked by:** 11 — 其余市场工具页重绘。

**Status:** resolved

- [ ] 移除 AH 比价页面及其所有入口
- [ ] 移除调试用页面钩子中指向 AH 比价的分支，其余分支不受影响
- [ ] 从涨跌统计页移除沪深港通资金卡，页面其余部分不受影响
- [ ] AH 比价与沪深港通的数据层方法及其解析测试**保留不动**，不在本票清理
- [ ] 数据源映射文档删除 AH 比价与沪深港通两行
- [ ] 无源功能目录与产品能力矩阵中相关条目的状态同步更新为「按新版设计下线」，而非伪装成「无数据源」
- [ ] 全库无对已移除页面的残留引用
- [ ] 既有测试全部通过

## Comments

本票刻意与 11 分离：下线是产品决策，重绘是设计工作。单独回退本票即可同时恢复两项能力的入口，而不必回退任何视觉工作。

## Answer

提交 `b566795`（`feat: retire AH comparison and HSGT card`）下线了 AH 比价页面、其调试入口，以及涨跌统计中的沪深港通资金卡和请求；设置中的用户可见目录也同步移除了这两项。README 数据源映射和产品能力矩阵已更新为“按新版设计下线”。

数据层保持不动：`ahComparison()`、`hsgtSummary()` 和对应的解析/领域契约测试仍保留在 DataSources、Services 与 FinanceTests，未把“表现层下线”错误扩散为能力删除。调度者扫描确认 App/Views 不再含 `AHCompareView`、`ah-comparison`、`case "ah"`、`market-stats.hsgt` 或 `hsgt.northbound` 残留，且 DataSources/Services 在本票范围内无差异。

为应对 Xcode 26.5 的 UI 自动化不稳定性，既有 Apple 搜索结果查询改为按同一稳定 identifier 查询完整无障碍树；边缘返回仍是真实左缘手势，只将纵向起点移出搜索历史的横向滚动区。五个根分区、嵌套路由和 Apple 三市场旅程均定向通过，未改产品回退逻辑或放宽目标断言。

验证：Spec/Standards 双轴终审均为 0 actionable；最终结果包 `/tmp/finance-ticket12-rework-final.xcresult` 在 iPhone 17 Pro / iOS 26.5 上为 147 项、144 通过、3 条件跳过、0 失败。调度者独立读取结果包并在同一模拟器完成 `BUILD SUCCEEDED`；未运行 FinanceLiveTests。
