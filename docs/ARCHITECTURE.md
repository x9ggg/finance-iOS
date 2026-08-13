# Nine finance 架构

本文描述最终交付的数据访问边界、状态模型和发布门禁。功能完成状态以产品能力矩阵（`CAPABILITY_MATRIX.md`）为准；验收证据见 `ACCEPTANCE.md`。

## 分层

```
Views / Components          仅渲染与交互；不构造 Provider URL，不解析响应
        │
AppSettings.repository      统一 Repository 入口（CachedDataProvider）
        │
ResilientMarketDataProvider 应用级 Router：能力/市场/锁源/2s 尝试/6s 总预算
        │
MarketSnapshotRouter        快照/搜索专用健康路由与单源一致性
        │
Tencent / Eastmoney / Yahoo 适配器：符号转换、HTTPS 拉取、脱敏解析 → 领域模型
```

- **Provider 契约**：`MarketDataProvider` 返回标准化 `Quote`、`MinuteChart`、`KLineBar` 等及 `SourceObservation`。
- **Repository**：`AppSettings.repository`（与 `provider` 同实例）对所有页面暴露缓存、合并请求和 stale-while-revalidate。
- **ViewModel / Loader**：首页使用 `HomeDiscoveryLoader` / `NewsChannelSession`；详情与列表以 `@State` + `.task` 请求 Repository，并通过 `LoadPresentationState` 表达终态。

## 状态模型

`LoadPresentationState` 闭合集合：

| 状态 | 含义 |
| --- | --- |
| `loading` | 尚无可用值，请求进行中 |
| `cached` | 展示缓存（stale-while-revalidate 或刷新失败后的保留值） |
| `fresh` | 在线且新鲜（含已收盘的最近有效报价） |
| `delayed` | 在线但来源声明延迟 |
| `stale` | 在线但观测时间超过交易时段阈值 |
| `offline` | 断网下的最后缓存 |
| `unsupported` | 当前锁源/市场无此能力 |
| `failed` | 无缓存且请求失败 |

详情页首载快照 + 当前图表；资金流、F10、个股新闻在 `LazyVStack` 接近可视区域后加载；逐笔在「明细」页签激活后加载。

## 路由与韧性

- 自动模式快照顺序：A/港 `腾讯 → Yahoo → 东方财富`，美股 `Yahoo → 腾讯 → 东方财富`。
- 每源尝试预算 **2 秒**；总预算 **6 秒** 给出数据或明确终态。
- 手动锁源不跨 Provider 混用；适配器内不得再 `TencentProvider()` / `YahooFinanceProvider()` 直连其它源。
- 同 key 请求合并；取消与参数变化阻止旧结果写回。
- 高频轮询仅在 `scenePhase == .active` 且页面 `.task` 存活时运行。

## 生产门禁

| 能力 | Debug | Release |
| --- | --- | --- |
| `UITestMarketProvider` / `UITEST_MARKET_FIXTURES` | 可用 | 编译剔除 |
| `UITEST_DETAIL` / `UITEST_PAGE` / `UITEST_CHART` | 可用 | 不可用 |
| `-UITEST_LAUNCH_METRICS` | 可用 | 可用（仅暴露启动计时 accessibility，不改变业务路径） |
| 测试 fixtures | `FinanceTests/Fixtures` | 不进入 App 包 |

脱敏日志使用 `AppPrivacyLogger`；诊断导出见 `docs/PRIVACY.md`。

## 测试分层

| 层 | Scheme / 位置 | 依赖公网 |
| --- | --- | --- |
| 契约 / 解析 / 路由 / 状态 | `Finance` → `FinanceTests` | 否 |
| UI 壳层与 fixture 旅程 | `Finance` → `FinanceUITests` | 否（DEBUG fixture） |
| 真实 A 股 tracer | `FinanceLiveTests`（opt-in） | 是 |

公开源漂移应只影响 `FinanceLiveTests`，不得伪装成默认 `Finance` scheme 的应用逻辑失败。

## 性能预算

| 指标 | 目标 |
| --- | --- |
| 冷启动到可交互壳层 | ≤ 1s（Release + 内核进程起点计时） |
| 缓存核心内容首显 | ≈ 300ms |
| 未缓存核心行情首批 | ≈ 2s |
| 开始备用源 | ≤ 3s |
| 数据或明确终态 | ≤ 6s |
| 列表滚动 / 图表拖动 | 目标约 60 FPS |

## 相关文档

- `docs/CAPABILITY_MATRIX.md` — 产品能力矩阵
- `docs/DATA_SOURCES.md` — 来源能力与限制
- `docs/PRIVACY.md` — 隐私与脱敏
- `docs/ACCEPTANCE.md` — 可重复验收证据

## Finance Agent 移植边界

Finance Agent 将按 `Finance/Agent/Core`（移植的算法源码）、`Bridge`（仓库和平台适配）、`Views`（iOS 呈现）与 `Resources`（提示词资源）隔离。Core 源自作者的独立 FA_desktop 项目；由唯一版权人直接重新许可后，以本仓库的 Apache-2.0 许可证发布。该来源不是 GPL-3.0 的下游再分发，详情见仓库根部 `NOTICE`。

FA_desktop 与 Finance_iOS 是两份独立演进的副本，漂移是已知且被接受的维护代价。控制手段是保持移植目录隔离，并以参考实现的黄金样本逐字段对拍；这降低漂移风险，但不宣称消除它。
