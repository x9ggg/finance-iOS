# Finance Agent：移植两阶段 K 线分析引擎，产出参考计划

Status: ready-for-agent

来源引擎：`FA_desktop`（`/Users/nineofour/MyProject/FinanceAgent/FA_desktop`，GPL-3.0，唯一版权人 nineofour）中的 `Sources/FinanceAgent/AI/` 及其必需依赖。
算法规格：`kline-two-stage-analysis` skill（`SKILL.md` / `references/FEATURES.md` / `references/CONTRACTS.md` / `references/PROMPTING.md` / `scripts/features.py`）。
界面来源：Claude Design 项目 `6fbf4fac-d423-403c-b52f-ada00ae8a949` 中的 `Finance 新版原型.dc.html`（Agent 入口胶囊、代码输入页、对话页、API Key sheet、设置「智能分析」分组）。

## Problem Statement

Nine finance 现在能把沪深港美的行情、图表、盘口、资讯和本地模拟盘完整地摆在用户面前，但**它只负责把数字显示出来，不负责帮用户读懂这些数字**。

用户打开一只股票的日 K，看到的是一条折线加几根均线。要判断"现在是趋势中还是震荡中""这根阳线是信号还是噪音""如果我错了，从哪个价位开始算错"，全靠用户自己的经验。而这类判断恰恰是有方法论的——市场周期分类、逐棒几何、波段结构、突破与失败、结构失效位——只是这套方法论在人脑里执行既慢又不稳定。

同时，直接把 K 线图丢给大模型是行不通的：模型看图会编造它"看到"的形态，看原始 OHLCV 数组会编造它算不出的均值，两者都会产生自信而错误的结论。用户不需要一个会幻觉的看图助手。

用户已经在另一个 macOS 项目（FA_desktop）里把这套方法论完整实现了一遍：程序先把 K 线预计算成四个结构化块，模型只读表不看图；诊断和决策分成两阶段，中间夹着程序的校验、归一与安全闸门；模型说不过程序——凡是能算的字段一律由程序裁定并覆写模型的说法。这套东西在 macOS 上跑通了，但 iOS 上没有。

## Solution

把 FA_desktop 的分析引擎**以源码形式移植进 Finance_iOS**，接到本仓库既有的行情 Repository 上，通过五处入口开放给用户。

引擎不变，接线全新：

- **数据不变**：K 线仍经 `AppSettings.repository` 取得，Finance_iOS 的数据层一行不动，FA_desktop 自带的五个行情适配器一个都不移植。Bridge 层只做 `KLineBar → KlineBar` 的字段映射。
- **算法不变**：EMA20/ATR14、16 列逐棒几何、结构辅助块、程序预填节点、五信号投票定方向、两阶段 JSON 契约、校验与归一、闸门短路、安全闸门做减法——全部照移植代码执行，Core 层只接受机械重命名，不接受逻辑改动。
- **产物是参考计划，不是投资建议**：阶段二按契约产出下单方向、下单方式与三价（入场 / 止损 / 止盈），但全程标注为「参考计划 · 不可执行 · 与模拟盘不联动」。安全边界不靠禁用词表，而靠引擎自带的一整套约束：仓位字段一律清除、胜率字段一律清除、三价与依据棒极点不符则重算、闸门判等待就不调用第二阶段、每一次程序改写都留痕。
- **拒绝回答是正常输出**：数据质量不合格、阶段一闸门判等待、阶段二安全闸门否决——三种情况都产出 No-Plan，并明确标出是哪一种。数据质量不合格时一次模型都不调用。
- **用户自带钥匙**：大模型服务商与 API Key 由用户在设置里配置，Key 只进 iOS 钥匙串且不可读回明文。首次使用前必须经过一次数据出境确认，且提供「查看本次将发送的完整内容」入口。

许可证随之明确：Finance_iOS 新增 Apache-2.0 LICENSE，移植代码由唯一版权人主动重新许可。

## User Stories

### 入口与选股

1. As a user reading the paper-trading tab, I want an Agent entry pill to the left of the search icon, so that I can start an analysis without leaving the tab I am already on.
2. As a user, I want the same Agent pill on the Home, Watchlist and Markets tabs, so that the entry is where I am rather than where the designer guessed I would be.
3. As a user, I want no Agent pill on the Settings tab, so that a configuration screen does not offer to analyse something.
4. As a user reading a stock detail page, I want an Agent pill in its header that goes straight into the conversation and starts analysing that stock, so that I do not retype a code I am already looking at.
5. As a user who entered the conversation from a stock detail page, I want the back gesture to return me to that detail page rather than to a code-entry screen I never saw, so that navigation matches how I arrived.
6. As a user, I want a six-cell code field with a numeric keypad, so that entering an A-share code is a single-thumb operation.
7. As a user, I want the stock name and its change percentage to appear the instant the sixth digit lands, so that I can confirm I typed the right company before spending a request.
8. As a user who typed a code that matches nothing, I want a clear message saying so, so that I do not sit waiting for an analysis that will never start.
9. As a user, I want a few common codes offered as one-tap shortcuts, so that trying the feature out costs no typing.
10. As a user interested in a Hong Kong or US stock, I want a search entry alongside the keypad, so that "any stock code" is not silently limited to mainland six-digit codes.
11. As a user, I want the current provider and model shown on the code-entry screen, so that I know what I am about to spend before I spend it.

### 配置

12. As a user, I want a dedicated Smart Analysis group in Settings, so that model configuration does not hide inside the data-source section.
13. As a user, I want to choose among the supported providers, so that I can use whichever account I already pay for.
14. As a user, I want each provider to arrive with a sensible default endpoint and model, so that a working configuration is two taps away.
15. As a user with a self-hosted gateway, I want to supply my own base URL, so that I am not restricted to the vendors the app happens to know.
16. As a user, I want the base URL to be rejected unless it is HTTPS, so that my key never leaves the device in the clear.
17. As a Claude user, I want to be told plainly that the official Anthropic endpoint is not supported and that a compatible gateway is required, so that I do not waste an afternoon debugging a key that was never going to work.
18. As a user, I want to pick a model from a known-good list, so that I do not have to remember model identifiers.
19. As a user, I want a button that refreshes the model list from my provider, so that models released after this app shipped are still reachable.
20. As a user refreshing the model list, I want the built-in known-good models preserved and the fetched ones merged in, so that a provider returning fifty embedding models does not bury the four I can actually use.
21. As a user whose model-list refresh failed, I want the built-in list to remain usable and the failure stated in one line, so that a network hiccup does not leave me with an empty picker.
22. As a user, I want to choose a decision stance, so that the analysis threshold matches how I actually trade.
23. As a user, I want the stance to default to the most conservative option, so that the app does not start out biased toward finding a trade.

### API Key

24. As a user, I want to enter my API key in a dedicated sheet rather than an inline row, so that a long secret is not squeezed into a settings cell.
25. As a user typing a key, I want a reveal toggle, so that I can check what I pasted.
26. As a user, I want a clear button on the key field, so that correcting a bad paste does not mean forty backspaces.
27. As a user, I want a "test connection" button that makes a minimal real request, so that I learn my key is wrong now rather than four steps into an analysis.
28. As a user testing a connection, I want authentication failures distinguished from network failures, so that I know whether to fix my key or my Wi-Fi.
29. As a user, I want my key stored in the iOS keychain and never in preferences, so that a preferences dump does not leak it.
30. As a user, I want my key excluded from device backups and from iCloud keychain sync, so that the app's claim about local-only storage is literally true.
31. As a user reopening the key sheet, I want the field to start empty rather than pre-filled with my stored key, so that a stored secret cannot be read back by anyone holding my unlocked phone.
32. As a user, I want the settings row to show a masked form of the stored key, so that I can tell a key is configured without exposing it.
33. As a user, I want to delete a stored key, so that I can revoke the app's access without uninstalling it.
34. As a user, I want my key excluded from diagnostic exports and logs, so that sharing a diagnostic summary never shares my credentials.

### 数据出境与知情

35. As a user opening the Agent for the first time, I want a one-time confirmation describing what will be sent and to whom, so that data leaving my device is a decision I made rather than one made for me.
36. As a user reading that confirmation, I want the categories of transmitted content stated precisely, so that "some information" does not stand in for a full candle table and a body of strategy text.
37. As a user reading that confirmation, I want an explicit list of what is never sent — my watchlist, my positions, my account balances, device identifiers, other stocks — so that I can tell the boundary from the marketing.
38. As a user, I want a "view exactly what will be sent" entry showing the real payload, so that the promise is verifiable rather than merely stated.
39. As a user, I want the confirmation to appear only once and be remembered, so that the app does not nag me before every analysis.
40. As a privacy-minded user, I want the app's privacy documentation updated to cover the model provider, so that the repository's stated boundaries stay accurate after this feature ships.

### 分析管线

41. As a user who just confirmed a code, I want the analysis pipeline shown as named steps that light up in order, so that a long wait reads as progress rather than as a hang.
42. As a user, I want the candle fetch to state how many bars were retrieved, so that I can see the analysis is working from a real window.
43. As a user, I want the locally computed feature table shown once it is ready, so that I can see the numbers the model is about to reason over.
44. As a user, I want the second stage streamed token by token, so that I can start reading before the model finishes.
45. As a user, I want to leave the page and have the in-flight request cancelled, so that navigating away does not keep spending my tokens.
46. As a user re-opening the same stock in the same session, I want the previous conclusion reused rather than re-billed, so that a back-and-forth navigation does not cost me money.
47. As a user who changed the model or the stance, I want a fresh analysis rather than the cached one, so that the setting I just changed actually takes effect.

### 分析结论

48. As a user, I want the market-cycle classification and the direction stated up front, so that I know what kind of market the rest of the conclusion is describing.
49. As a user, I want direction decided by the program's five-signal vote rather than by the model's impression, so that the most consequential label in the output cannot be talked into changing.
50. As a user, I want per-bar summaries for the most recent bars, so that the conclusion is anchored to specific candles rather than to a general mood.
51. As a user, I want each per-bar classification to come from the geometry table rather than from the model's reading, so that the same candle is never described two different ways.
52. As a user, I want support and resistance levels drawn from actual swing pivots, so that the levels are reproducible rather than invented.
53. As a user, I want an explicit structural invalidation level, so that I know the price at which the whole reading stops being true.
54. As a user receiving a reference plan, I want entry, stop and take-profit as a complete set or not at all, so that I am never handed half a plan.
55. As a user, I want the plan's order type limited to limit or breakout orders, so that every plan is one I could have replayed against history.
56. As a user, I want position sizing absent from the output, so that the app never implies how much of my money to commit.
57. As a user, I want win-rate estimates absent from the output, so that a model's confidence is not dressed up as a statistic.
58. As a user, I want every reference plan labelled as non-executable and unconnected to the paper-trading account, so that I cannot mistake it for an order.
59. As a user, I want a fixed disclaimer that the app writes rather than the model, so that the one paragraph that must always be correct cannot be rewritten by a hallucination.
60. As a user, I want the reasoning to reference the stance I chose, so that I can tell the setting affected the judgement.

### 拒绝与降级

61. As a user whose candle data failed its quality checks, I want to be told before any model is called, so that bad data costs me nothing.
62. As a user seeing a No-Plan result, I want its source labelled as data quality, first-stage gate or second-stage safety gate, so that I know whether the problem is my data or the market's ambiguity.
63. As a user seeing a No-Plan result, I want the machine-readable reason code shown alongside a plain-language explanation, so that I can report it precisely if it looks wrong.
64. As a user whose first-stage gate returned "wait", I want the second stage skipped entirely, so that the safety decision cannot be relitigated into a trade.
65. As a user receiving a No-Plan result, I want the first-stage diagnosis still displayed, so that a refused plan does not throw away the analysis I paid for.
66. As a user receiving a No-Plan result, I want follow-up questions still available, so that I can ask why.
67. As a user whose model returned malformed output, I want the retry to happen automatically with the disputed fields called out, so that one bad response does not end the run.
68. As a user, I want retries capped, so that a persistently broken response does not drain my quota.
69. As a user, I want program rewrites of the model's output recorded and viewable, so that I can see where the program overruled the model and why.
70. As a user with a suspended or newly listed stock, I want the continuity and sufficiency checks to catch it, so that the analysis is not run on a broken series.
71. As a user, I want freshness claims withheld when the trading calendar is unknown, so that the app never asserts data is current when it cannot know.

### 追问

72. As a user who read a conclusion, I want suggested follow-up questions, so that I can go deeper without composing a prompt.
73. As a user, I want follow-up answers to cite the same computed numbers as the original conclusion, so that the conversation stays anchored to one set of facts.
74. As a user, I want a free-text input so that I can ask something the suggestions did not cover.
75. As a user asking about peer comparison, I want to be told plainly that cross-sectional sector data was not part of this analysis, so that the limitation is stated rather than improvised around.
76. As a user, I want my conversation discarded when I leave, so that a stale conclusion is never presented as current on a later day.

### 呈现

77. As a user on a phone, I want the conversation to show the pipeline, the conclusion and the follow-ups by default, so that the screen is not buried under tables.
78. As a user who wants the evidence, I want a collapsible "analysis basis" section containing the candle table, the geometry table, the structural block, the program nodes and both decision traces, so that everything is available without being imposed.
79. As a user opening a wide table on a narrow screen, I want it to scroll horizontally within its own container, so that the page itself never scrolls sideways.
80. As a user, I want all figures in the tables rendered in the app's monospaced numeric style with hairline separators, so that the Agent looks like the rest of the app rather than like a bolted-on panel.
81. As a VoiceOver user, I want every new control — entry pills, keypad keys, the key sheet, follow-up chips — to carry a label and a stable identifier, so that the feature is usable without sight.
82. As a user, I want gain and loss colours in the Agent to follow my configured convention, so that red and green mean the same thing here as everywhere else in the app.

### 工程与治理

83. As a maintainer, I want the ported engine kept in its own directory tree, so that I can tell at a glance which code came from upstream.
84. As a maintainer, I want the ported code limited to mechanical renames, so that reconciling against upstream later is a diff I can actually read.
85. As a maintainer, I want the rename list recorded, so that the next person does not have to rediscover why a type is called something different here.
86. As a maintainer, I want golden-sample tests comparing the Swift feature computation against the reference Python implementation, so that a subtle porting error surfaces as a failing test rather than as a wrong conclusion.
87. As a maintainer, I want the strategy corpus added as a directory reference, so that syncing an upstream update does not mean editing the project file.
88. As a maintainer, I want the repository to carry an explicit licence, so that publishing it actually grants anyone the right to use it.
89. As a maintainer, I want the drift risk between this copy and upstream recorded in the architecture documentation, so that it is a known cost rather than a future surprise.
90. As a maintainer, I want the Agent vocabulary added to the domain glossary, so that later contributors do not invent synonyms for stage, gate and reference plan.

## Implementation Decisions

### 移植范围与边界

**移植进来**：`AI/` 全部 24 个文件（`MarketFeatures`、`KlineFeatures`、`KlineTableRenderer`、`MarketCycleClassifier`、`DecisionTree`/`DecisionNodes`、`PromptAssembler`、`PromptLibrary`、`StrategyRouter`、`PatternRouting`、`Validator`、`Stage1Normalizer`、`Stage2Normalizer`、`ReferencePlanContract`、`TwoStageOrchestrator`、`LLMClient`、`ProviderProfile`、`TokenLedger`、`FreeChatSession`、`AIContracts`、`ForecastConflict`、`ModelComparison` 等）、`DataQualityGate`、`TradingCalendar`、`Records` 中承载分析运行与留痕的必需部分、`AnalysisSnapshot` 所在的序列身份类型，以及 `Resources/prompts` 与 `Resources/prompts_internal` 全部文本资源。

**不移植**：FA_desktop 的全部行情适配器、回放引擎、预测评估、跟踪会话等与回测记账相关的模块，以及全部 macOS 视图层。

**理由**：`AI/` 层除一个 SwiftUI 引用外只依赖 Foundation，无 AppKit，可直接用于 iOS。`DataQualityGate` 硬依赖 `TradingCalendarProviding`，而其区域性股票日历恰好覆盖沪深、香港与美股并带节假日规则——正是本仓库服务的三个市场。`TwoStageOrchestrator` 硬依赖分析运行与留痕类型，无法与之切割。

### 目录与命名

移植代码落在一个专属的 Agent 目录树下，内部分为四层：**Core**（移植代码，尽量原样）、**Bridge**（适配、钥匙串、设置桥接、传输校验）、**Views**（新界面）、**Resources**（提示词资源，以目录引用方式加入工程）。物理隔离是控制上游漂移代价的手段，也是日后对账的前提。

**唯一允许的 Core 改动是机械重命名**：上游的应用设置聚合类型与本仓库既有的全局设置类型同名，必须重命名上游侧（连同其引用文件）。重命名清单记入实施票据，供后续与上游对账。

### 数据接线

K 线经 `AppSettings.repository` 的既有 K 线能力获取，周期为日线、根数 120、复权口径复用既有的图表能力矩阵逻辑（能前复权则前复权，否则退回该源支持的第一种）。Bridge 负责把仓库的 K 线模型映射为引擎的 K 线模型：补齐序号（最新为 1）与收盘标记，时间戳转为毫秒，并调用引擎自带的字段净化。

映射结果先过数据质量闸门，得到「合格快照」或「不合格结论」。合格才进入两阶段编排。

### 两阶段编排

完全遵循算法规格：程序预计算四个块 → 前置数据闸门 → 阶段一诊断（12 个必填键）→ 五类校验与九步归一 → 策略路由 → 闸门短路判定 → 阶段二决策（顶层 5 键 + 决策 9 键）→ 安全闸门做减法 → 交付。

**程序权威不可协商**：方向由五信号投票裁定并覆写模型输出；逐棒类型服从几何表；程序预填节点不接受模型覆盖；入场价按依据棒的极点重算；结构辅助块由程序注入。

**闸门短路是安全设计**：第一阶段闸门结论为等待或未知时，第二阶段根本不被调用。

**重试有上限且带禁改清单**：只有输出契约类失败可重试，最多两次，重试消息必须包含禁止修改的字段清单。额度类失败从不重试。

### 服务商与模型

服务商清单、默认端点、默认模型、已知可用模型列表与上下文窗口全部以移植进来的服务商档案为准。设计稿中的服务商与模型清单已过期，作废；仅保留其交互形式（设置行点击轮换、底部 sheet 输入 Key）。

模型列表刷新为**按钮触发**：请求服务商的模型端点，成功则与内置已知可用列表**合并去重**，失败则保留内置列表并提示一行。结果只存内存，不落盘。不做自动拉取。

Claude 档案的端点为空、需用户自填 OpenAI 兼容网关；设置页必须就此给出明确提示，因为客户端只实现了 OpenAI 兼容的流式协议。

传输为 SSE 流式，第二阶段逐字呈现。基址必须是 HTTPS，校验放在 Bridge。

### 凭据存储

API Key 存入 iOS 钥匙串，可访问性等级为「解锁后可访问且仅限本机」——不带「仅限本机」则会同步至 iCloud 钥匙串与备份，与承诺不符。

**不可读回明文**：Key 写入后，界面只能覆盖或删除，不能回显。Key sheet 打开时输入框为空，占位符显示掩码；显隐切换只作用于本次输入的草稿。设置行显示掩码形式。

Key 经既有的日志脱敏与诊断策略处理，不进诊断导出。留痕写入时以密钥作为脱敏项传入。

### 留痕与持久化

分析运行的留痕由引擎写入磁盘，落在应用**缓存目录**（不进备份），并接入设置页既有的「清理缓存」一并清除。会话消息本身不持久化——离开页面即弃。

这是对「纯内存」的一次有意放宽：留痕是算法「每一次改写都要记录改了什么、为什么」的落地，是可审计性的载体。

### 结果缓存与用量

同一次应用运行内，按「代码 + 交易日 + 模型 + 决策档位」缓存第二阶段结论，重复进入不重复计费；不落盘。

Token 控制：表按分层窗口截取后发送（全量仅用于计算），几何表默认输出最近 40 行以对齐结构块窗口；第二阶段优先走前缀链，不重复附表，只附重算后的结构块与覆盖声明。

### 界面

**入口**：Agent 胶囊出现在首页、自选、市场、模拟盘四个根页面的页头动作位（既有页头已有该插槽，位置在搜索图标左侧），以及个股详情页页头。设置页不出现。图标使用系统的火花符号，胶囊沿用既有胶囊组件形制，配色用强调色柔和底 + 强调色描边与前景。

**详情页入口直接开始分析**，不经过代码输入页；返回时回到详情页。

**代码输入页**：六格代码框 + 数字键盘（含清除与退格），第六位落下即匹配名称与涨跌幅，未命中给提示；常用代码快捷；另有搜索选股入口以覆盖港美股；页脚标注当前服务商与模型。

**对话页**：默认呈现管线步骤、流式结论与追问建议。表①②、结构块、程序节点与两条决策轨迹收进默认折叠的「分析依据」区，展开后各表在自身容器内横向滚动，沿用既有设计令牌的等宽数字与发丝线密排。

**No-Plan 卡片**：统一形制，但**必须标明来源**（数据质量 / 阶段一闸门 / 阶段二安全闸门），并同时给出机器码与中文解释。第一阶段诊断照常展示，追问照常可用。

**首次确认页**：按类别精确说明发送内容，明确列出不发送项，并提供「查看本次将发送的完整内容」入口展示真实载荷。确认状态持久化，只出现一次。

### 许可

仓库新增 Apache-2.0 授权文件。移植代码由唯一版权人主动重新许可——移植范围内的源文件不带 GPL 文件头，许可仅存在于上游仓库根部，因此改写工作限于新增授权声明与来源说明，不需要逐文件改头。

架构文档需明确记载：本副本与上游是两份独立演进的拷贝，漂移是已知代价，对账手段是目录隔离 + 黄金样本对拍。

## Testing Decisions

好的测试只断言外部可观察的行为：喂进去什么、拿出来什么、边界上发生了什么。不断言私有方法、不断言中间状态、不为测试而暴露内部结构。

**不新增测试接缝。** 复用三个既有接缝，外加移植代码自带的一个协议注入点。

### 接缝一：领域契约（既有，参照模拟账户契约测试的写法）

- **K 线映射与数据质量闸门**：喂入构造的 K 线序列，断言合格 / 不合格与具体问题码。必覆盖：空数据、不足最低根数、时间乱序、时间重复、非有限数值、最高价低于最低价、序列连续性缺口（对应停牌）、快照中含未收盘棒、日历未知因而不得声称新鲜。
- **黄金样本对拍**：以参考 Python 实现的机器可读输出为基准，逐字段比对 Swift 侧的指标、逐棒几何、结构辅助块与程序预填节点。这是移植保真度的唯一硬保证，覆盖预热期空值、零幅棒、包含关系优先级、五信号投票的净胜票门槛。
- **凭据存储**：写入、读取存在性、掩码形式、删除、以及**读取原文的路径不存在**。

### 接缝二：两阶段编排（移植代码自带的流式客户端协议注入点）

注入回放式假客户端，喂入 fixture 响应，断言编排行为——这是能拿到的最高接缝，正好落在「离开设备」的边界上：

- 合法响应 → 两阶段依次完成，产出通过校验的结论。
- 缺必填键 / JSON 语法错误 / 正文无 JSON → 自动重试，重试消息包含禁改清单，重试次数不超过上限。
- 额度类失败 → 不重试，直接终止。
- 模型给出的方向与程序投票不一致 → 程序结论胜出。
- 模型给出的逐棒类型与几何表不一致 → 几何表胜出。
- 第一阶段闸门为等待或未知 → **断言第二阶段客户端从未被调用**，产出 No-Plan 并标记来源为阶段一闸门。
- 第二阶段输出含仓位或胜率字段 → 被清除。
- 三价与依据棒极点不符 → 入场价被重算，且改写被记录。
- 有计划但终局标记不为成交 → 判为不一致。
- 数据质量不合格 → **断言客户端从未被调用**，No-Plan 来源标记为数据质量。

### 接缝三：UI 旅程（既有，fixture 驱动）

扩展既有的 UI 测试行情夹具机制，增加一个 Agent 夹具开关以注入回放式客户端。UI 层**只验证可达性与呈现**，不验证编排逻辑：

- 五处入口可达；详情页入口直接进入对话。
- 代码输入、匹配提示、未命中提示、搜索入口可达。
- 首次确认页出现且只出现一次；「查看完整载荷」可打开。
- 对话页出现结论；「分析依据」可展开且宽表在自身容器内滚动。
- No-Plan 卡片出现且来源标签可见。
- Key sheet 可打开、可输入、可测试、可保存；**重开后输入框为空**。
- 新增控件具备无障碍标识。

不得为了在 UI 层验证编排而扩展测试数据源——编排的行为承诺全部由接缝二承担。

### 架构门禁

沿用既有源码级断言的做法，最小扩展：断言界面层不直接构造引擎的传输客户端、不自行拼接服务商地址、不绕过 Repository 取 K 线。

## Out of Scope

- **Anthropic 原生协议适配**。客户端只实现 OpenAI 兼容的流式协议；Claude 需用户自备兼容网关。原生协议是一块独立工作，不与移植混做。
- **本地推理（Ollama 一类）**。永不适配——与仓库的 HTTPS-only 传输约束冲突，且不值得为此开传输层例外。
- **回测、假设胜率、计划回放、预测评估、模型对比、跟踪会话**。上游有这些模块，本次全部不移植。
- **会话历史持久化**。分析留痕落缓存目录，但对话消息不存。
- **板块横截面数据**。追问涉及同业比较时，明确说明本次分析未纳入该数据，不临时接入板块成分股。
- **A 股一字板特判**。涨跌停导致的零幅棒会被判为平盘且各比值为空，本次不为它改动逐棒类型的判定优先级——那会连锁影响五信号投票。记为已知失真。
- **Agent 输出的英文本地化**。策略语料与语言规则为写死的中文。
- **界面层移植**。上游的决策图与决策面板是 macOS 侧栏布局，本次全部重画。
- **与模拟盘联动**。参考计划不生成委托、不预填下单面板、不影响账户。

## Further Notes

### 有意接受的代价

1. **两份副本会漂移**。目录隔离与黄金样本对拍是控制手段，不是消除手段。
2. **Agent 的模型输出只有中文**，即使应用语言设为英文。这与仓库「所有新界面文案必须中英双语」的既有规则冲突——界面外壳文案仍双语，模型产出不双语，须在文档中显式说明而非假装已覆盖。
3. **Claude 官方端点直连不可用**。
4. **相当比例的分析会以 No-Plan 收场**。这是设计意图：一个肯说「这段行情我不分析」的工具比一个每次都给答案的工具可信。产品叙事需要主动解释这一点，否则会被当成故障。
5. **算法阈值是为高频连续市场调的**，直接跑在 A 股日线上。首版一字不改，失真项记账，后续再议。

### 需要更新的文档

- 项目自述：TODO 段改写为已实现描述；「不依赖第三方 SDK、CocoaPods 或 Swift Package」一句需加注——移植代码是**入库**而非依赖；技术栈表补一行；补授权说明。
- 新增授权文件与来源、重新许可声明。
- 隐私文档：新增大模型服务商一节，涵盖发送内容清单、凭据存储与不可读回、留痕落缓存目录。
- 架构文档：Agent 三层结构、移植来源、漂移风险与对账方式。
- 能力矩阵：Agent 作为一项能力，依赖 K 线能力，据此说明哪些数据源与市场可用。
- 仓库约定与领域词表：把阶段一 / 阶段二、闸门、No-Plan、程序权威、逐棒几何、参考计划等术语纳入，防止后续贡献者发明同义词。

### 拆票建议

按可独立验收拆为九票，依赖关系为 `01 → 02 → 03 → (04 ‖ 06) → 05 → 07 → 08 → 09`：

1. 许可证、目录骨架、资源目录引用与重命名清单
2. Core 移植至编译通过 + 黄金样本对拍
3. K 线映射层与数据质量闸门接线
4. 钥匙串、设置「智能分析」分组、服务商 / 模型 / 档位、模型列表刷新
5. API Key sheet（输入 / 测试连接 / 保存 / 不可读回）
6. 五处入口胶囊、代码输入页、搜索选股入口
7. 首次确认页与「查看完整载荷」
8. 对话页：管线、流式结论、分析依据折叠区、No-Plan 三来源卡片
9. 追问、结果缓存、用量控制、文档与最终验收

第 2 票是最大的一块，也是唯一可能需要二次拆分的——待实际移植时按编译错误规模决定。

### 决策沿革

本规格由一次多轮设计盘问收敛而成。以下早期结论在过程中被推翻，**不得按早期版本实现**：

| 早期结论 | 最终 |
| --- | --- |
| 禁止指令性措辞与具体价位 | 保留三价，改用越权字段校验 + 参考计划标注 |
| 非流式返回 | 流式（客户端本就是流式） |
| 均线 / 区间分位 / 量能比 特征集 | 换为 EMA20 / ATR14 + 逐棒几何 + 结构块 + 程序节点 |
| 阶段一失败则本地合成诊断续跑 | 违反程序权威，改为按契约重试；闸门等待则短路 |
| 按应用语言决定提示词语言 | 语言规则写死中文 |
| 从 Python 重新实现 | 直接移植现成 Swift 实现 |
| 纯内存不持久化 | 放宽：留痕落缓存目录，会话消息仍不存 |
| 排除留痕模块、不移植交易日历 | 两者均为硬依赖，一并移植 |
| Core 一行不改 | 放宽为「只接受机械重命名」 |
| 免责声明由模型产出 | 由应用常量拼接，永不经过模型 |
| 服务商照设计稿五家 | 以移植进来的服务商档案为准 |
