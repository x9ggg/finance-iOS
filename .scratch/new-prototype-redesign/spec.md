# Nine finance：按「Finance 新版原型」重做表现层并新增模拟盘

Status: ready-for-agent

来源原型：Claude Design 项目 `6fbf4fac-d423-403c-b52f-ada00ae8a949` 中的 `Finance 新版原型.dc.html`（依赖 `ios-frame.jsx` 提供 402×874 设备框，`support.js` 为其运行时，二者均不进入本仓库）。

## Problem Statement

Nine finance 已经具备三市场行情、图表、A 股工具集、F10、资讯、隐私与诊断等能力，但它的界面是「用系统组件把功能摆出来」的结果——`Form`、`List` 默认样式、系统分段控件、卡片圆角 12 的灰底块、`.accentColor` 系统蓝。用户拿到的是一个功能齐全但**没有自己面孔**的行情应用：

- 信息密度低。一屏能看到的行情行数远少于成熟行情软件，卡片内边距和圆角吃掉了大量纵向空间。
- 视觉无层级。所有区块都是同一种灰底圆角卡，指数、自选、要闻在视觉上等重，用户无法一眼定位主视觉。
- 深色模式下涨跌色饱和度偏高（固定 RGB，无深浅变体），长时间盯盘刺眼。
- 缺少「盘口感」。等宽数字、发丝线密排表、涨跌渐变色带这些行情软件的基本语汇一个都没有。

同时，用户希望在不接入任何券商交易通道的前提下练习交易决策——记录一个本地模拟账户的持仓、委托、成交与净值变化。当前应用完全没有这个能力。

用户已经用 Claude Design 产出了一份完整的可点击原型，覆盖全部五个主页面、个股详情、搜索、资讯、打板、龙虎榜、新股日历和一个模拟买入面板，并给出了深浅两套共 30 个颜色令牌。原型即本次的规格。

## Solution

保持**数据层一行不动**（Provider 适配器、`ResilientMarketDataProvider`、`MarketSnapshotRouter`、`CachedDataProvider`、`WatchlistStore`、图表域与指标计算全部原样保留），只重写表现层，并新增一个纯本地的模拟盘领域。

新表现层建立在一套显式设计令牌之上：深色以 `#0A0B0D` 打底、浅色以 `#FBFAF8` 打底，配面板色、抬升色、两档发丝线、三档文字色、强调色与琥珀警示色。所有数值一律等宽并按位对齐，列表退回发丝线分隔的密排表，涨跌幅度以行左侧的渐变色带表达强弱，页内维度切换统一为胶囊 chip。应用外壳的导航条与标签栏改为自绘以匹配原型的紧凑页头，但保留系统的右滑返回与标签页状态保持。

信息架构按原型调整为五个 Tab：**首页 / 自选 / 市场 / 模拟盘 / 设置**。资讯从一级 Tab 降为二级页面，入口在首页「要闻」区块。原型未绘制的四项能力（AH 比价、沪深港通、F10 的财务/十大股东/分红三页签、K 线复权与主副图指标菜单）下线。

模拟盘是一个初始资金 100 万的本地限价单账户。它**不生成任何行情**：撮合完全依据应用已有的公开行情快照——买单只在限价不低于快照价时成交、卖单只在限价不高于快照价时成交，成交价取快照价而非用户输入价；不满足条件的委托一直挂着，等下一次行情刷新再判定。费用按沪深实际口径计提（佣金、印花税、过户费）。

原型中所有伪造的数据一律不移植。原型用种子噪声函数生成的迷你走势线，在真实实现中改为一条独立的慢刷新数据轨道；取不到数据时**留空，不画线**。

## User Stories

### 视觉语言与设计令牌

1. As a user who watches the market for long stretches, I want a deep near-black background instead of the system grouped-list grey, so that the screen is less fatiguing in a dark room.
2. As a user, I want a complete light palette as well as a dark one, so that the app remains readable outdoors without me switching to a different app.
3. As a user, I want to choose between following the system appearance, forcing dark, or forcing light, so that the app's appearance is under my control.
4. As a user, I want the appearance setting to default to following the system, so that the app behaves like every other iOS app until I say otherwise.
5. As a user, I want gain and loss colours to have distinct dark-mode and light-mode variants, so that red and green are not oversaturated against a near-black background.
6. As a user, I want to keep choosing red-up/green-down or green-up/red-down, so that the redesign does not take away a preference I already rely on.
7. As a user, I want every number in the app rendered in a monospaced face with aligned digits, so that columns of prices and percentages scan vertically without jitter.
8. As a user, I want list rows separated by hairlines rather than padded cards, so that one screen shows substantially more instruments.
9. As a user, I want a subtle gradient band on the leading edge of each quote row scaled to the size of its move, so that I can spot the biggest movers without reading every percentage.
10. As a user, I want in-page dimension switches to be pill-shaped chips rather than system segmented controls, so that the switches read as part of the app rather than as system chrome.
11. As a user, I want section captions rendered as small letter-spaced grey labels, so that structure is legible without consuming a full heading's worth of space.
12. As a colour-vision-deficient user, I want direction still carried by `+`/`-` signs and arrows, so that the denser layout does not make colour the only signal.

### 应用外壳与导航

13. As a user, I want five tabs — Home, Watchlist, Markets, Paper Trading, Settings — so that the paper account is a first-class destination.
14. As a user, I want news demoted from a tab to a page reached from the Home headlines block, so that the tab bar is spent on things I open every session.
15. As a user, I want a compact left-aligned page header showing the section name, today's date, market session status and a search entry, so that the top of the screen carries information instead of whitespace.
16. As a user, I want the market session status ("closed", "trading", "lunch break") shown as a small pill in the header, so that I know whether the prices I am reading are moving.
17. As a user, I want a custom tab bar matching the prototype's proportions and colours, so that the bottom of the screen belongs to the same design as the rest.
18. As a user, I want switching away from a tab and back to preserve its scroll position and any pushed pages, so that navigation does not lose my place.
19. As a user, I want pushed pages to carry a custom header with a back chevron, a title and a subtitle line, so that secondary pages state both what I am looking at and where it came from.
20. As a user, I want the standard iOS edge-swipe-to-go-back gesture to keep working on every pushed page, so that the redesign does not cost me a system-level muscle memory.
21. As an iPad user or a user in landscape, I want the single-column layout centred at a bounded width, so that dense tables do not stretch into unreadably wide rows.
22. As a VoiceOver user, I want every custom-drawn control — tabs, back button, chips, rows — to keep an accessibility label and a stable identifier, so that replacing system chrome does not make the app unusable to me.

### 首页

23. As a user, I want the primary index rendered as a large hero price with its change, so that the single most important number on the screen is unmistakable.
24. As a user, I want a sparkline under the hero index, so that I see the shape of the session, not just its endpoint.
25. As a user, I want the session's turnover, advancing count, declining count and limit-up count under the hero, so that I can read market breadth without leaving Home.
26. As a user, I want a proportional advance/decline bar, so that breadth is legible at a glance.
27. As a user, I want two secondary index cards beside the hero, so that I can compare the main boards without navigating.
28. As a user, I want a horizontally scrolling row of tool entries — limit-up radar, dragon-tiger board, fund flow, breadth statistics, sectors, new issues, convertible bonds — so that every market tool is one tap from Home.
29. As a user, I want a preview of my first few watchlist entries with price and change, so that Home answers "how are my positions doing" immediately.
30. As a user, I want a "see all" link from the watchlist preview, so that I can go deeper without hunting for the tab.
31. As a user, I want a compact newswire list of the latest headlines with timestamps, so that I can catch market-moving news from Home.
32. As a user, I want a link from the newswire to the full news page, so that the demoted news section stays reachable.

### 自选

33. As a user, I want market-group chips (all / A-shares / HK / US) above my watchlist, so that I can narrow a long list to one market.
34. As a user, I want a summary line showing today's aggregate move and the up/flat/down counts of my watchlist, so that I get a portfolio-level read before scanning rows.
35. As a user, I want a column header row, so that I can tell which column is which in a dense table.
36. As a user, I want to tap the rightmost column header to cycle the displayed field between change percent, change amount, market cap, turnover rate and traded value, so that one table serves several questions.
37. As a user, I want each row to show name, market badge, code, sparkline, last price and the selected field with a secondary value beneath it, so that a row answers most questions without a tap.
38. As a user, I want to swipe a row to delete it, so that pruning my watchlist stays a one-gesture action.
39. As a user, I want to long-press and drag a row to reorder it, so that I can rank my watchlist without an edit-mode button cluttering the design.
40. As a user, I want reordering to happen without the app entering a visible edit mode, so that system handles and delete badges never appear over the custom row design.

### 市场

41. As a user, I want market page chips for A-shares, sectors, Hong Kong and US, so that switching market scope is one tap.
42. As a user, I want a three-up index strip at the top of the market page, so that each scope opens with its own benchmarks.
43. As a user, I want a horizontally scrolling row of ranking chips — gainers, losers, change amount, volume, turnover value, turnover rate, so that I can re-sort the board without a menu.
44. As a user, I want a numbered ranking table with rank, name, code, last price and change percent, so that leaderboards read like leaderboards.
45. As a user, I want to tap any ranking row to open that security's detail page, so that discovery flows into inspection.

### 模拟盘

46. As a user, I want a local paper-trading account seeded with one million in cash, so that I can practise decisions without opening a brokerage account.
47. As a user, I want the account clearly badged as simulated everywhere it appears, so that I can never mistake it for a real brokerage position.
48. As a user, I want total assets displayed as the headline figure, so that account performance is the first thing I read.
49. As a user, I want today's profit and loss in both absolute and percentage form, so that I can judge the session.
50. As a user, I want an equity curve of my account, so that I can see the trajectory rather than a single snapshot.
51. As a user, I want summary tiles for total P&L, position market value and available cash, so that the account's composition is explicit.
52. As a user, I want tabs for positions, orders and fills, so that current state and history are separated.
53. As a user, I want each position row to show quantity, average cost, current price, market value, portfolio weight and P&L in both forms, so that I can evaluate a holding without arithmetic.
54. As a user, I want a gradient band on each position row scaled to its P&L, so that winners and losers are visually sorted.
55. As a user, I want to tap a position to open the security's detail page, so that I can investigate before acting.
56. As a user, I want a buy entry point from the paper account, so that I can add a position without first finding the stock elsewhere.
57. As a user, I want a sell/rebalance entry point listing my holdings, so that I can reduce a position from the account screen.
58. As a user, I want an order ticket with a price stepper, so that I can set a limit price precisely.
59. As a user, I want a "last price" button on the ticket, so that I can snap the limit to the current quote in one tap.
60. As a user, I want a quantity stepper working in board lots, so that quantities stay legal for the A-share market.
61. As a user, I want quarter / third / half / all position-size chips, so that I can size an order against available cash without arithmetic.
62. As a user, I want the ticket to show how many shares my cash can buy and how much cash is available, so that I never submit an unaffordable order.
63. As a user, I want the ticket to show the estimated total including fees, so that costs are visible before I commit.
64. As a user, I want the fee basis stated on the ticket, so that I know which commissions and taxes are being modelled.
65. As a user, I want an order that cannot execute at my limit to rest as pending rather than silently filling, so that the simulation teaches me how limit orders actually behave.
66. As a user, I want a pending order to fill on a later refresh when the quote reaches my limit, so that the account reacts to real market movement.
67. As a user, I want fills recorded at the quoted price rather than at the price I typed, so that the simulation never flatters me with a better fill than the market offered.
68. As a user, I want to cancel a pending order, so that I can withdraw a stale limit.
69. As a user, I want the order and fill history to show time, side, name, code, price, quantity, amount and status, so that I can review my decisions.
70. As a user, I want the paper account persisted across launches, so that a multi-week practice run survives restarts.
71. As a user, I want an explicit statement that paper orders never touch a broker, so that the boundary is unambiguous.
72. As a user, I want a way to reset the paper account, so that I can start a fresh practice run after a bad streak.

### 个股详情

73. As a user, I want a large price with change and percent as the top of the detail page, so that the security's state is legible at arm's length.
74. As a user, I want the quote's source and observation time on the same line, so that I know where the number came from and how old it is.
75. As a user, I want degraded data states — delayed, stale, cached, offline — called out in amber on that same line, so that the denser design never lets an old cache pass as live.
76. As a user, I want a twelve-cell metrics grid (open, high, low, previous close, volume, turnover, turnover rate, amplitude, volume ratio, P/E, P/B, market cap), so that the fundamentals I check most are on one screen.
77. As a user, I want chart period chips for intraday, five-day, daily, weekly, monthly and minute periods, so that timeframe switching is immediate.
78. As a user, I want the chart to keep long-press-and-drag inspection, so that I can read any point's values.
79. As a user, I want an order book / trade detail toggle beneath the chart, so that I can switch between depth and tape.
80. As a user, I want five levels of depth with proportional volume bars, so that I can read the book's balance.
81. As a user, I want a fund flow section broken into extra-large, large, medium and small orders on a centred diverging bar, so that I can see which cohort is buying.
82. As a user, I want a compact F10 profile grid, so that I can check the basics without leaving the page.
83. As a user, I want recent news for this security at the bottom of the page, so that I can connect price action to events.
84. As a user, I want a persistent bottom action bar with watchlist toggle and paper buy, so that the two actions I take from a detail page are always reachable.
85. As a user, I want the watchlist toggle to reflect current membership, so that I know whether I am already following the security.
86. As a user, I want fields with no available public source to be omitted rather than shown as zero or a placeholder number, so that the page never fabricates data.

### 搜索、资讯与市场工具

87. As a user, I want a search page with a search field, recent views and search history chips, so that repeat lookups are fast.
88. As a user, I want to add a security to my watchlist directly from a search result, so that I do not need to open it first.
89. As a user, I want news channel chips (live, headlines, companies, global, strategy), so that I can filter the feed.
90. As a user, I want news rows showing time, tag, headline, summary and source, so that I can triage without opening each item.
91. As a user, I want a load-more control on the news feed, so that I can read further back.
92. As a user, I want the limit-up radar with pool-type chips and rows showing streak badge, industry, seal time and seal amount, so that the board reads like a trading tool.
93. As a user, I want the dragon-tiger board showing the listing reason, net buy and turnover, so that I understand why each name appeared.
94. As a user, I want the IPO calendar showing subscription date, issue price and allocation rate, so that I can plan subscriptions.

### 数据诚信与性能

95. As a user, I want sparklines to be drawn only from real intraday data, so that the shape I read is the market's, not a random walk.
96. As a user, I want sparklines to refresh on a slower cadence than prices, so that adding them does not multiply network traffic.
97. As a user, I want sparklines fetched only for rows I can actually see, so that a long watchlist does not fire a burst of requests.
98. As a user, I want a row with no sparkline data to simply omit the line, so that absence is visible rather than faked.
99. As a user, I want breadth statistics to load when I scroll to them rather than blocking the first frame, so that Home stays fast to open.
100. As a user, I want long ranking lists to scroll smoothly, so that the denser design does not cost frame rate.

### 设置

101. As a user, I want display settings for appearance, language and gain/loss colour convention, so that presentation preferences live together.
102. As a user, I want data-source settings for source selection, auto-refresh interval and the unsupported-capability catalogue, so that sourcing behaviour is inspectable.
103. As a user, I want a privacy and diagnostics section with data limitations and cache clearing, so that I can understand and control what the app stores.
104. As a user, I want the diagnostics export, privacy rules and paper-account reset available inside the data-limitations page, so that the settings list stays as compact as the design intends without those capabilities disappearing.
105. As a user, I want each settings group to carry an explanatory footnote, so that I understand what a setting actually changes.

## Implementation Decisions

### 范围边界

- 本次是**表现层重写**。`DataSources/`、`Services/` 中的路由、缓存、图表域、指标计算、自选存储、隐私诊断构建器一律不改动其对外契约。`ARCHITECTURE.md` 的分层图与状态模型继续有效。
- 页面继续经 `AppSettings.repository` 这一个 Repository 边界取数，不得下沉到具体 Provider。`LoadPresentationState` 的八态闭合集合保持不变。

### 设计令牌

新增一个设计系统模块，承载令牌与原型组件。令牌取值直接来自原型的 CSS 自定义属性，深浅双份（原型 `PAL` 常量，此处内联因为它比散文更精确地编码了这项决策）：

| 令牌 | 深色 | 浅色 | 用途 |
| --- | --- | --- | --- |
| `bg` | `#0A0B0D` | `#FBFAF8` | 页面底 |
| `panel` | `#131518` | `#FFFFFF` | 标签栏、底部操作条、面板 |
| `raised` | `#1C1F24` | `#EFEEEA` | 搜索框、步进按钮、抬升块 |
| `line` | 白 7% | 黑 9% | 行分隔发丝线 |
| `line2` | 白 14% | 黑 18% | 边框、未选中 chip 描边 |
| `fg` | `#EDEFF2` | `#16181C` | 主文字 |
| `fg2` | `#A5ACB5` | `#5F656C` | 次要文字 |
| `fg3` | `#7A828B` | `#6E747C` | 三级文字、字段名 |
| `acc` | `#4C9BF5` | `#1F6FE0` | 强调、选中态、链接 |
| `accInk` | `#06121F` | `#FFFFFF` | 强调底上的反白字 |
| `accSoft` | acc 14% | acc 10% | 选中 chip 底 |
| `amber` | `#E8B341` | `#B9822A` | 模拟标记、降级状态警示 |
| `flat` | `#8A9099` | `#8A9099` | 零值/缺失方向 |
| `up` / `down` | `#FF4D45` / `#16B872` | `#DE342B` / `#0E9A5C` | 涨/跌**基色** |

`up` / `down` 不直接暴露给视图。视图取用的涨跌色仍经由既有的涨跌约定路由（红涨绿跌 / 绿涨红跌），令牌只替换该约定映射到的具体色值。这同时消除了既有设计规范中登记的「涨跌色不随深色模式自适应」问题。

### 字体与无障碍

- 全局锁定动态字体档位。密排行情表使用固定磅值以保证多列对齐，这是对既有「一切数字用动态类型」规则的**有意偏离**，须在设计规范文档中登记。
- VoiceOver 标签、`accessibilityValue`、复合行的 `children: .ignore` 归并策略、以及既有的 `accessibilityIdentifier` 命名空间（`tab.*`、`home.launcher.*`、`watchlist.row.*`、`pool.row.*`、`ipo.row.*`、`load.state.*`）**一条不减**，并新增自绘 chrome 所需的返回按钮与根页头标识。
- 涨跌方向继续同时由符号与颜色表达。

### 应用外壳

- 标签栏：保留 `TabView` 承担选中绑定与各标签页状态保持，隐藏其系统视觉，自绘的标签栏叠加其上。这样既得到原型的外观，又不必手写状态保持。
- 导航：保留 `NavigationStack` 与系统返回手势，隐藏系统导航栏，页头由自绘视图承担。根页面页头为「标题 + 日期 + 休市胶囊 + 搜索」，二级页面页头为「返回 + 主标题 + 副标题 + 页面级操作」。
- iPad 与横屏：移除侧栏分栏布局，统一走单列并居中限宽。
- Tab 集合变更为 home / watchlist / markets / paper / settings；news 从 Tab 集合移除，改为二级页面。

### 列表容器

- 自选与各排行榜继续使用系统列表容器，但清零行内边距、隐藏系统分隔线与行背景，以获得原型的逐像素版式，同时保留单元格复用与左滑操作。
- 排序采用拖放式重排，不进入编辑模式，避免系统重排把手与删除圆点覆盖在自绘行上。

### 模拟盘领域

新增一个模拟账户服务，纯本地、无网络、以 JSON 持久化到应用文档目录。它是本次唯一的新领域逻辑。

- 初始资金与费率均为固定常量：初始资金一百万；佣金按成交额万分之二点五、单笔最低五元；卖出加收印花税千分之零点五；沪深加收过户费十万分之一。费率口径在下单面板脚注中明示。
- 委托状态机（源自原型交互，此处内联因为它精确编码了撮合承诺）：

```
提交 ─▶ pending ──[买单: 限价 ≥ 快照价]──▶ filled(成交价 = 快照价)
          │      └─[卖单: 限价 ≤ 快照价]──▶ filled(成交价 = 快照价)
          └──[用户撤单]────────────────────▶ cancelled
```

  `pending` 在每次持有该标的的行情刷新时重新判定。撮合**永不使用用户输入价作为成交价**，也永不生成行情。
- 今日盈亏 = Σ(持仓数量 × (现价 − 昨收))，现金部分不计入。总盈亏 = 总资产 − 初始资金。
- 净值曲线按自然日快照，同日覆盖。
- 买入校验：数量为整手、现金足额（含费用）；卖出校验：不超过持仓数量。
- 重置入口置于「数据来源与限制」二级页内部。

### 走势线数据轨道

- 走势线数据独立于价格刷新，走更长的缓存有效期，需要在既有响应缓存中新增一档更长的 TTL 档位。
- 仅对当前可见行发起请求；无数据时不绘制该行的走势线，不使用任何合成或占位序列。
- 首页涨跌家数条在滚动接近时才加载，不阻塞首帧。

### 按原型下线的能力

以下四项在原型中未出现，本次下线；其数据层方法与解析测试保留，仅移除 UI 入口与页面：

1. AH 比价页面。需同步移除调试用页面钩子中对应的分支。
2. 涨跌统计页内的沪深港通资金卡。
3. F10 的财务、十大股东、分红三个页签，仅保留概况。
4. K 线的复权选择器与主图/副图指标菜单；图表锁定为单均线主图加成交量副图。指标计算代码保留不动。

数据源映射文档需同步删除 AH 比价与沪深港通两行。

### 对原型的两处受控偏离

1. **数据溯源**：原型仅在详情页报价头右上显示「来源 / 时间」。保留该版式，但在同一行内以琥珀色追加降级词（缓存 / 延迟 / 过期 / 离线）。这守住既有隐私文档中「过期缓存不得伪装为实时」的承诺，视觉成本接近零。
2. **设置页**：主列表严格按原型编排。诊断导出、隐私说明、模拟账户重置三项收进「数据来源与限制」二级页内部——原型未绘制该二级页的内部，不构成删除指令。

### 本地化

新增界面文案全部进入既有字符串目录，并**同时补齐英文**。现有目录英文覆盖率为百分之百，UI 测试在英文环境下运行，缺译会直接导致断言失败。

## Testing Decisions

好的测试只断言外部可观察行为：用户看得到的文字、能点到的控件、重启后仍在的数据、以及模块对外承诺的返回值。不断言私有属性、内部方法调用顺序或视图层级结构。

**不新增任何测试接缝。** 沿用两条既有接缝：

### 接缝 A —— fixture 驱动的 UI 旅程（最高层，既有）

位置：`FinanceUITests`，配合既有的 fixture 数据源与 `UITEST_MARKET_FIXTURES` 开关，不依赖公网。

覆盖：五 Tab 巡航、自绘返回、自选增删与重排、市场页 chip 切换与排行渲染、详情页周期切换与底部操作条、搜索加自选、资讯频道与加载更多、打板/龙虎榜/新股列表，以及模拟盘的**面板可达性**（从详情页与模拟盘页打开下单面板、调价调量、提交后委托出现在列表中）。

**模拟盘的撮合激活不在本接缝验证。** 「挂起的委托在后续行情变化后成交」需要 fixture 数据源具备「同一标的两次刷新返回不同价格」的能力，为此扩展测试数据源的成本高于收益；该行为整条下沉到接缝 B，以确定性的领域测试覆盖。接缝 A 只验证用户能把单提交进去、并看到它以正确状态出现。

现有 UI 用例依赖系统标签栏与系统导航栏的选择器，自绘 chrome 后全部失效，需改写为标识符选择器：标签用既有的 `tab.*` 命名空间，返回按钮与根页头新增标识。既有的自选行标识与左滑删除断言可原样保留。原先经 News 标签进入资讯的旅程改为经首页要闻入口进入。

走势线相关的 UI 断言只验证「有数据时画线、无数据时该行不出现线」这一可观察差异，不要求 fixture 数据源新增分时条目。

### 接缝 B —— 模拟账户领域契约（既有）

位置：`FinanceTests`，纯函数、无网络、确定性。

覆盖：撮合判定（买卖两个方向、边界相等、不满足时保持挂起）、**挂起委托在后续快照满足限价时被激活成交**（喂入两次不同价格的快照序列）、成交价取快照价而非输入价、费用计算（佣金下限、卖出印花税、过户费）、现金与持仓记账的守恒、整手与足额校验的拒绝路径、撤单、持久化往返（写入后重新载入等值）、净值快照同日覆盖、今日盈亏与总盈亏公式。

该接缝承担模拟盘的**全部行为承诺**。为此账户服务必须以「喂入快照」的方式接受行情，而不是自己去取——取数由页面完成、撮合由服务完成，二者的边界即本接缝。

先例：仓库中既有的偏好设置测试与基本面计算测试即为同类纯领域测试；本接缝与它们同层同风格。

### 架构门禁（既有子接缝，非行为测试）

既有验收测试已有读取源码文本以强制架构约束的先例（例如断言视图层不得直接开启网络会话、必须经 Repository 边界取数）。在同一处最小限度扩展三条门禁：视图层不得出现裸红绿色或十六进制字面量（必须走令牌）、已下线视图不得残留引用、字号锁定已在应用根部施加。这些是门禁而非行为断言，须与行为测试区分标注。

### 不做的测试

- 不做逐像素截图比对。原型是网页产物，与 SwiftUI 的字体度量、发丝线取整、混色行为存在系统性差异，像素比对会产生大量无意义失败。版式正确性由 UI 旅程断言加人工目视核对承担。
- 不为设计令牌本身写取值测试。令牌是常量表，测试它等于把常量抄两遍。

## Out of Scope

- 数据层的任何行为变更：路由顺序、回退策略、超时预算、解析逻辑、符号映射一律不动。
- 接入任何券商交易通道，或让模拟盘产生、推断、外推任何行情数据。
- 新增数据源，或为已下线的四项能力寻找替代数据源。
- 交付尚无可靠公开数据源的能力（Level-2 十档、期权期货、公告研报、实时推送等）——无源功能目录继续如实保留。
- 逐像素复刻原型的转场动画曲线；采用系统原生转场。
- 改变应用的设备族支持范围。
- 推送通知、Widget、Watch 应用、实时活动。
- 模拟盘的多账户、融资融券、港美股交易、历史回测与绩效归因。

## Further Notes

- **原型中的伪造数据清单**（一律不移植）：走势线的种子噪声生成函数、写死的贵州茅台与上证指数样本、硬编码的资金流四档金额、F10 概况八字段样例值、逐笔明细序列、委比数值、以及「第 42 个交易日」这类样例文案。真实实现中，无源即留空。
- **原型声明但未绘制的页面**：首页工具行中的「资金流」「涨跌」「转债」三项在原型里有入口无目标页。这三项视为原型承认的功能，沿用现有页面并按新令牌重绘，不属于下线范围。
- **下线的连带死代码**：AH 比价、沪深港通、财务/十大股东/分红三项的 Provider 方法在移除页面后将无调用点。本次保留这些方法与其解析测试不动，避免削弱数据层；如需清理应另开工单。
- **既有设计规范文档需整篇重写**。该文档自述为「描述代码现状，不是提案」，代码全换后整篇失效。其「待统一项」章节改写为「有意偏离登记」，收录固定磅值、字号锁定、自绘 chrome、iPad 单列限宽、溯源行压缩五项。该文件目前尚未提交，重写无历史包袱。
- **建议的实施分段**（每段结束保持可编译）：令牌与组件库 → 应用外壳 → 模拟盘领域 → 四个根页面 → 详情页与其余二级页面及下线动作。第二段与第四段是风险最高的定调点，建议在这两处停下人工核验后再继续。若拆分为子工单，按此顺序编号并在 map 中登记。
- 无 `CONTEXT.md`、无 ADR 目录，本规格未与任何既有架构决策记录冲突；`ARCHITECTURE.md` 的分层、状态模型、路由预算、生产门禁与测试分层全部继续有效。
