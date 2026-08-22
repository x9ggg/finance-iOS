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
- `CONTEXT.md` — 领域词表（含智能分析术语）

## Finance Agent

智能分析落在独立目录树，不改动 `Finance/DataSources/` 与 `Finance/Services/`。

| 层 | 路径 | 职责 |
| --- | --- | --- |
| Core | `Finance/Agent/Core` | 自 FA_desktop 入库的算法。只允许机械重命名，禁止逻辑改动 |
| Bridge | `Finance/Agent/Bridge` | `KLineBar` 映射、数据质量闸门接线、钥匙串、HTTPS 基址校验、`authorize`、不启用 `FreeChatSession` 的追问会话 |
| Views | `Finance/Agent/Views` | 入口、代码输入、确认页、对话、设置与 Key 面板 |
| Resources | `Finance/Agent/Resources` | 提示词与策略语料，以目录引用加入工程 |

移植来源是作者的独立项目 FA_desktop（GPL-3.0，唯一版权人 nineofour）。入库范围由版权人重新许可为 Apache-2.0，不是 GPL 下游再分发。详见 `NOTICE` 与 `Finance/Agent/PORT_MANIFEST.md`。

**漂移是已知代价。** FA_desktop 与本仓库是两份独立演进的副本。对账手段是目录隔离加上相对参考 Python 的黄金样本逐字段对拍；这降低风险，不消除漂移。对拍按上游口径生成，**通过不等于每一个字段语义正确**（见下方 pullback）。

界面层不得直接构造引擎传输客户端 `LLMClient`、不得自行拼接服务商地址或聊天补全路径、不得绕过 `AppSettings.repository` 取 K 线。K 线周期为日线、分析窗 120 根已收盘；复权口径复用既有图表能力矩阵。

### Agent 重构边界与会话规则

- `AgentSnapshotLoader` 是 Bridge 到 `AppSettings.repository` 的唯一行情入口；Bridge 负责规范化、非阻断质量诊断和 20 根模型前提路由。Views 只消费 `AgentAnalysisPipelineProgress` / `AnalysisSnapshot` 等展示模型。
- 质量诊断（数量不足 120、连续性缺口、陈旧、日历未知）在存在可解析已收盘 K 线时以警告继续；少于 20 根时保留本地事实并跳过两个模型阶段。Core 的阶段一闸门和阶段二安全闸门仍不可绕过或弱化。
- 空响应、无可用已收盘 K 线、解析/解码失败和网络/传输失败是明确的技术失败；它们不伪装成数据质量 No-Plan。No-Plan 仅来自阶段一闸门或阶段二安全闸门的正常裁决。
- Repository 的短时行情缓存继续保留，但缓存只复用行情，不复用分析结论。每次进入 `AgentAnalysisFlow` 都清空页面会话并重新运行本地计算；满足 20 根前提的阶段一/阶段二会再次调用模型，可能产生新的模型费用。
- Bridge 不恢复跨页面分析结果，也不把追问消息写入持久化会话；同一页面内的追问冻结本次 `AnalysisSnapshot`。离开页面由 Views 取消运行和流式写回。

Agent 页面是唯一允许覆盖根部字号环境的长文案页面：其卡片使用可换行布局与安全区 composer，并显式支持 Dynamic Type。新增管线行、诊断、指标、标签、气泡、推荐项、重试、设置和输入控件必须同时提供可理解的 VoiceOver label/value 与稳定 `agent.*` identifier；阅读顺序固定为页头 → 管线 → 指标/诊断 → 结论/对话 → 输入区。模型正文继续遵守中文输出契约，界面外壳遵守现有语言资源规则。

### 已知代价

1. **与上游漂移**：目录隔离与黄金对拍是控制手段，不是消除手段。
2. **模型产出只有中文**，即使应用语言为英文。这与「所有新界面文案中英双语」冲突——界面外壳仍双语，策略语料与模型正文不双语。
3. **官方 Anthropic 端点不可用**。客户端只实现 OpenAI 兼容 SSE；Claude 必须走兼容网关。本地推理（Ollama 一类）因 HTTPS-only 永久不适配。
4. **A 股一字板失真**：涨跌停造成的零幅棒会被判为平盘且各比值为空。不为它改逐棒类型优先级，以免牵动五信号投票。
5. **相当比例分析以 No-Plan 收场是设计意图**，不是故障。
6. **pullback 字段缺陷**（票 02）：上游 `pullbackMetrics` 取窗口**最旧**枢轴，回撤深度恒为窗口边缘值，棒数恒为窗口长度减一，结构辅助块却以「自最近极点回撤」为标题**写入送往模型的正文**。黄金对拍按该上游口径生成，故对拍通过不代表该字段正确。修复归属上游，本仓库不得改 Core。本仓库侧唯一落点：Bridge `AgentBasisCaliber` 持有缺陷标注（`AgentBasisKnownDefectField`）与该字段展示侧取数（`pullbackFact` 经标注的 factKind 映射构造）。上游跟踪：[FA_desktop#18](https://github.com/nineofoursyrup/FA_desktop/issues/18)。
7. **几何表未截取 40 行**（票 10）：规格与参考实现都要求「多棒形态在全量棒上计算，再截取最新若干行输出」，逐棒几何默认最近 40 行以对齐结构块窗口。上游 `KlineFeatures.renderKlineFeatureTable` 已有 `limit` 参数，但 `PromptAssembler` 两处调用都没传，阶段一发出全窗约 120 行 × 16 列。这一块大约是预期的 3 倍，是阶段一消息里最大的一块，直接偏离 token 预算。修复须改 Core `PromptAssembler`，本仓库不得改。本仓库侧唯一落点：Bridge `AgentBasisCaliber`——送往模型的表由冻结 Core 组装，属主持有截取口径的权威定义（`promptGeometryRows` 及其结构窗常量），展示侧几何表从该口径取数；上游修复落地后，本仓库只需在属主一处调整镜像。阶段二对支持前缀链的提供方仍不重复附表。上游跟踪：[FA_desktop#17](https://github.com/nineofoursyrup/FA_desktop/issues/17)。
