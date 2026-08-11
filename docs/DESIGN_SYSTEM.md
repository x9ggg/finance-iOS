# Nine finance 设计系统

本文描述当前 SwiftUI 实现的视觉、导航和数据呈现规则；它不是提案。新增表现层代码必须复用这里登记的令牌和组件，并保持 [ARCHITECTURE.md](ARCHITECTURE.md) 的 Repository 边界与状态模型。

权威实现位置：

| 关注点 | 代码 |
| --- | --- |
| 颜色令牌与字体入口 | `Finance/Components/DesignSystem.swift` |
| 应用壳、页头、标签栏和返回手势 | `Finance/App/FinanceApp.swift`、`Finance/Components/AppChrome.swift` |
| 报价行、加载态、走势线与溯源 | `Finance/Components/SharedViews.swift` |
| 分时与 K 线图表 | `Finance/Components/MinuteChartView.swift`、`Finance/Components/KLineChartView.swift` |
| 涨跌约定与数值格式 | `Finance/Services/Format.swift` |

## 令牌

所有表现层颜色都从 `DesignTokens` 取得。视图不得写颜色十六进制字面量，也不得直接使用 `.red` 或 `.green`；涨跌方向只经 `UpDownColor`，以保留用户的涨跌颜色约定。

| 令牌 | 深色 | 浅色 | 用途 |
| --- | --- | --- | --- |
| `bg` | `#0A0B0D` | `#FBFAF8` | 页面底色 |
| `panel` | `#131518` | `#FFFFFF` | 标签栏、底部操作条、面板 |
| `raised` | `#1C1F24` | `#EFEEEA` | 搜索、步进与抬升控件 |
| `line` | 白 7% | 黑 9% | 发丝线分隔 |
| `line2` | 白 14% | 黑 18% | 边框与未选中 chip |
| `fg` / `fg2` / `fg3` | `#EDEFF2` / `#A5ACB5` / `#7A828B` | `#16181C` / `#5F656C` / `#6E747C` | 主、次、三级文字 |
| `acc` / `accInk` / `accSoft` | `#4C9BF5` / `#06121F` / `acc 14%` | `#1F6FE0` / `#FFFFFF` / `acc 10%` | 强调、强调底文字、选中底 |
| `amber` | `#E8B341` | `#B9822A` | 模拟盘和降级警示 |
| `flat` | `#8A9099` | `#8A9099` | 平盘、未知和缺失方向 |

`DesignTokens` 内部还保存深浅两套红、绿方向基色；它们不对视图公开。`UpDownColor.up`、`.down`、`.for_(_:)` 和 `.comparing(_:to:)` 根据 `GainLossConvention` 路由到正确颜色，并同时以正负号或箭头传达方向。零值和无值使用 `flat`，不伪装成涨跌。

## 字体、密度与可访问性

`DesignTypography.number` 使用等宽系统字体，所有价格、比例、成交量、金额和排行数字均由它渲染；普通文字使用 `DesignTypography.text`。格式化统一经过 `Format`，缺失公开字段留空或显示业务空态，绝不以零值、种子走势或样例数字补齐。

- `FinanceApp` 在应用根部施加 `.dynamicTypeSize(.medium)`，使密排报价列在所有页面保持一致。
- 行和表格以 `DesignTokens.line` 发丝线分隔；页面横向留白通常为 16 pt，密排行纵向留白由各行控制。
- `AppSectionCaption` 是小号、加字距的三级文字区块标题；`AppCapsuleChip` 是页内维度与状态的胶囊。
- 复合行情行使用合并的 VoiceOver 元素；自绘标签、返回、chip 和走势图均带标签与稳定标识。既有标识空间 `tab.*`、`home.launcher.*`、`watchlist.row.*`、`pool.row.*`、`ipo.row.*`、`load.state.*` 保持不变。

## 组件目录

| 组件 | 用途 |
| --- | --- |
| `AppTabBar` | 叠加在隐藏系统视觉的 `TabView` 之上，提供五个持久 Tab 与 `tab.*` 标识 |
| `AppRootPageHeader` / `AppDetailPageHeader` | 根页的标题、日期、市场状态、搜索；二级页的返回、标题和副标题 |
| `AppHairlineDivider` | 按显示比例对齐的单像素分隔线 |
| `QuoteRow` / `IndexCard` | 密排报价行与指数摘要；方向色均走 `UpDownColor` |
| `MarketSparklineView` | 仅绘制真实分时数据；无数据时不画线 |
| `DataUnavailableView` / `LoadingErrorView` | 无源与错误终态，不以占位数字代替数据 |
| `QuoteObservationView` | 来源、观测时间和缓存/延迟/过期/离线状态；降级状态使用琥珀色 |
| `MinuteChartView` / `KLineChartView` | Canvas 图表与长按拖动查价 |
| `QuoteNavigationLink` / `LazyView` | 长列表进入详情的延迟构造导航 |

## 页面骨架

根壳使用 `TabView` 保存每个根页的导航栈和滚动位置，隐藏系统标签栏后由 `AppTabBar` 呈现。页面在 iPad 和横屏也使用居中的单列，最大宽度为 `AppLayout.maximumColumnWidth`（720 pt）。二级页面使用 `appDetailChrome`，系统边缘右滑返回仍由 `NavigationStack` 处理。

| 根页 | 主要骨架 | 二级入口 |
| --- | --- | --- |
| 首页 | 指数主视觉、市场概览、工具、自选预览、要闻 | 搜索、资讯、市场工具与个股详情 |
| 自选 | 市场筛选 chip、汇总、列头、可删改且可拖放重排的密排行 | 个股详情 |
| 市场 | 市场范围 chip、三指数条、排行 chip 与榜单 | 排行、板块、统计、打板、龙虎榜、资金流、新股与转债 |
| 模拟盘 | 总资产、净值、汇总格、持仓/委托/成交与下单入口 | 持仓、买入/卖出限价面板与个股详情 |
| 设置 | 显示、数据源、隐私与诊断摘要 | 数据来源与限制、无源目录、隐私规则、模拟账户重置 |

个股详情固定为报价与溯源、十二格中有源指标、周期 chip、分时或单均线 K 线加成交量、五档/逐笔切换、延迟加载的资金流、F10 概况和个股新闻；底部始终保留自选和模拟买入动作。F10 的财务、股东、分红页面，AH 比价页面，以及统计页中的沪深港通资金卡均没有表现层入口。相应数据层契约保留在其原有边界中。

## 图表规范

- 图表全部使用真实的 `MinuteChart` / `KLineBar` 域模型。可见行才请求慢刷新走势线；没有分时数据时，走势线和 Canvas 折线都省略。
- 分时图以昨收居中，走势和成交量以涨跌约定着色；长按后显示同一真实采样点的时间、价、涨跌和成交量。
- K 线锁定为单均线主图和成交量副图；周期由详情页 chip 切换，没有复权、主图指标或副图指标菜单。
- 数据溯源同报价行显示，缓存、延迟、过期和离线不应被排版或颜色弱化为“实时”。

## 有意偏离登记

以下是为行情阅读而保留的有意偏离，不是待办项：

| 偏离 | 原因与落实 |
| --- | --- |
| 固定磅值 | 密排行情表与 Canvas 采用固定字号，确保数字列稳定对齐。 |
| 字号锁定 | 应用根部锁定 `.medium`，防止辅助字号破坏多列报价的可扫描性。 |
| 自绘 chrome | 标签栏与页头为自绘外观，但 `TabView`、`NavigationStack` 和系统返回手势仍负责状态与导航。 |
| iPad 单列限宽 | 不使用侧栏；横屏与 iPad 居中且限制为 720 pt，避免表格行过宽。 |
| 溯源行压缩 | 来源、时间和降级状态优先保持在同一紧凑行，空间不足时由组件折行。 |

## 变更检查

新增或修改表现层时，至少确认：颜色走令牌和涨跌路由；数字走等宽字体与 `Format`；无源字段不造数；自绘控件有 VoiceOver 标签和稳定标识；取数只经 `AppSettings.repository`；DEBUG fixture 与页面跳转钩子不进入 Release。架构门禁位于 `FinanceTests/FinalAcceptanceTests.swift`，它们是发布约束，不是用户行为测试。
