# 03 — K 线映射与数据质量闸门

**What to build:** 本仓库既有的行情 Repository 取到的日 K，能被送进移植进来的引擎；送进去之前先过一道数据质量闸门，产出「合格快照」或「不合格结论」。一只停牌过的股票、一只上市不足二十个交易日的新股、一段时间戳乱序的数据——这些都必须在**调用任何模型之前**被拦下并说清原因，而不是让引擎在破损序列上算出一份自信的结论。

**Blocked by:** 02 — 引擎移植与黄金样本对拍。

**Status:** resolved

K 线仍走 `AppSettings.repository` 的既有 K 线能力：日线、120 根、复权口径复用既有图表能力矩阵的逻辑（能前复权则前复权，否则退回该源支持的第一种）。本仓库数据层一行不动。

- [x] Bridge 层把仓库的 K 线模型映射为引擎的 K 线模型：补齐序号（最新为 1，未收盘为 0）、补齐收盘标记、时间戳转毫秒，并调用引擎自带的字段净化
- [x] 映射后的序列先过数据质量闸门，输出合格快照或不合格结论
- [x] 交易日历为沪深、香港、美股三个市场提供会话与节假日判定；**日历未知时不得声称数据新鲜**
- [x] 契约测试覆盖全部问题码：空数据、已收盘棒不足、时间戳乱序、时间戳重复、非有限数值、最高价低于最低价、序列连续性缺口（对应停牌）、快照含未收盘棒、日历未知无法断言新鲜
- [x] 契约测试覆盖港股与美股的映射，不只沪深
- [x] 未收盘棒不参与分析——断言其被排除
- [x] 取数失败、能力不支持、数据源回退等既有失败路径在本层有明确表达，不被吞掉

## Comments

- 2026-08-13 主调度规划：本票不就地拆分。改动虽涉及仓库模型、Bridge、移植 Core 的数据质量契约和三市场日历，但 Core 与日历实现已经由 02 完整移植；本票应收敛为一个 Bridge 适配器及其领域契约测试，拆开会割裂“映射后立即过闸门”的单一交付闭环。
- `/implement` 配置 3 名评审员：一名通用正确性评审、一名测试/边界评审、一名规格与计划对齐评审。理由是本票没有 UI 爆炸半径，但失败代价高（排序、形成中棒、日历新鲜度或 OHLC 处理错误会污染后续全部结论），且验收矩阵包含多类相互作用的数据问题码。
- 实现方必须先读：`spec.md` 的 Out of Scope 与末尾“决策沿革”、本票、`map.md`、02 的 Comments/Answer；随后读 `Finance/Models/Quote.swift`、`Finance/Services/AppSettings.swift`、`Finance/DataSources/MarketDataProvider.swift`、`Finance/Services/ChartDomain.swift`、`Finance/Views/StockDetailView.swift` 中现有复权选择逻辑，以及 `Finance/Agent/Core/Models/Kline.swift`、`Finance/Agent/Core/Data/DataQualityGate.swift`、`Finance/Agent/Core/Data/BarCloseWait.swift`、`Finance/Agent/Core/Data/TradingCalendar.swift`、`Finance/Agent/Core/Models/MarketSeriesIdentity.swift` 和现有 FinanceTests 契约测试约定。特别注意 Core 的 `normalized()` 会机械修复 `high < low`，Bridge 不能因此吞掉本票要求的 `invalid_ohlc_consistency`，但也绝不可改 Core 逻辑。
- 2026-08-13 实现笔记（本票未做 04+）：`DataQualityGate.evaluate` 会先丢掉形成中棒再把剩余棒 `closed=true` 重编号，因此正常合格路径发不出 `forming_bar_in_snapshot`；契约测试改为直接断言 `AnalysisSnapshot.isPureClosed` / `closedBarsOnly` 不变量。`normalized()` 在 open/close 仍落在互换后区间时也会吞掉 raw `high < low` 与部分 NaN/Inf，Bridge 边界补回 `invalid_ohlc_consistency` / `non_finite_ohlc`，未改 Core。06 必须走 `RepositoryKlineQualityPipeline.fetchAndEvaluate`（传入 `AppSettings.repository`），不要自己取 K 线或调用模型。实际成交源在自动回退后仍不可观察（K 线没有 `SourceObservation`）；本层只显式记录 `dataSourceKind` / `intendedSource` / `allowsFallback` / repository 身份，未改 DataSources。10 仍需处理上游 `FreeChatSession` 写盘与「会话不持久化」的冲突。
- 2026-08-13 评审修订交接：分析窗口仍是 120 根已收盘；生产取数 `count = 121`，以便丢掉至多一根形成中头后仍够 120。日线头棒是否形成中看交易所日历日 + `MarketClock.status`（`.closed` 之后当日棒必须进快照），不用 Core `isBarStillForming("1d")` 的 +24h。`forming_bar_in_snapshot` 是死后门，验收接受「不变量 + 头棒排除」证明，禁止为了出码去改 Core。`intendedSource` / `allowsFallback` 只是路由意图，不是自动回退后的实际成交源；06 不得把它们当成交源展示，也不要为了观察成交源去改 DataSources。`fetchAndEvaluate` 只把 `CancellationError` 再抛出，其它失败走 `.failed`。
- 2026-08-13 窗口切片：送进 `DataQualityGate` 的必须是分析窗本身（有形成中头则 `head + 最新 120 已收盘`，否则只送最新 120 已收盘）。Core 会先扫完整 closed 序列再 `prefix`，多取的那根最旧棒若带停牌缺口或 raw OHLC 缺陷，不得让合格窗失败。06 不要把 `mapping.bars` 全长当闸门输入。

## Answer

本票交付 `RepositoryKlineMapping` 与 `RepositoryKlineQualityPipeline` 两个 Bridge 组件，并新增 26 个领域契约测试。生产接线约定由 06 把 `AppSettings.repository` 作为既有 `MarketDataProvider` 传入；本层固定请求日 K，分析目标为最新 120 根已收盘棒，能前复权时选择 `.qfq`，否则选择能力矩阵返回的第一项，能力为空或取数失败时返回明确失败结果。

映射仅做仓库 oldest-first 到引擎 newest-first 的存储序翻转，不按时间戳排序或去重；时间戳转换为毫秒，形成中头棒为 `seq = 0 / closed = false`，最新已收盘棒从 `seq = 1` 递增，并逐棒调用引擎 `normalized()`。日线形成中状态按交易所日历日与 `MarketClock` 判断，沪深、香港、美股分别接入既有会话与交易日历；未知日历只会给出 `unknown_calendar_cannot_assert_freshness`，不会宣称数据新鲜。

为保证形成中头被排除后仍有 120 根已收盘棒，Repository 请求 121 根；送入 `DataQualityGate` 的范围严格切为“形成中头 + 最新 120 closed”或“最新 120 closed”。被排除的最旧加取棒不会以连续性缺口、raw `high < low`、NaN/Inf 污染分析窗；相同缺陷位于最新 120 根内时仍会被拦截。Core 的字段净化会掩盖部分 raw OHLC 缺陷，因此 Bridge 只对精确分析窗补回对应问题码，Core 保持零改动。正常闸门会先剔除形成中棒，故 `forming_bar_in_snapshot` 按既有裁决以 `AnalysisSnapshot.isPureClosed` 与 `closedBarsOnly` 不变量证明，没有为了出码修改 Core。

实现阶段使用 `grok-4.6 / xhigh` 与 `/implement --effort 3`，本票不拆分；三名评审分别覆盖通用正确性、测试边界与规格/计划对齐。首轮发现“请求 120 导致盘中只余 119”及日线收盘判定问题并修复；主调度把关又发现最旧第 121 根可能污染闸门，随后用同任务恢复会话完成精确窗口修复。最终聚焦测试覆盖全部问题码、精确窗口边界、SH/SZ/HK/US 映射、未收盘棒排除、复权选择以及 fetch/unsupported/fallback/cancellation 表达。

经开发者授权，最终独立验收在 `gpt-2-grok` workspace sandbox 外由全新 `grok-4.6 / xhigh` 会话执行，以允许 Xcode 宏插件和模拟器伪终端正常工作。iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）Debug 构建成功；构建结果包为 `/tmp/finance-ticket03-final-acceptance-build.xcresult`。聚焦结果包 `/tmp/finance-ticket03-final-acceptance-focused.xcresult` 为总计 26、通过 26、跳过 0、失败 0；完整 `Finance` scheme 结果包 `/tmp/finance-ticket03-final-acceptance-full.xcresult` 为总计 179、通过 176、跳过 3、失败 0、预期失败 0。主调度随后直接读取两个 xcresult，数字一致；`git diff --check` 通过，`Finance/DataSources/`、`Finance/Services/` 与 `Finance/Agent/Core/` 相对基准 `3be0956` 均为零改动，工程文件仅新增 4 行契约测试注册。
