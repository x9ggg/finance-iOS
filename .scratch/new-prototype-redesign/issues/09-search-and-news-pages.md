# 09 — 搜索与资讯页

**What to build:** 用户点搜索，看到一个搜索框、最近浏览列表与搜索历史 chip；搜索结果每行可以直接加自选，不必先点进去。用户从首页要闻进入资讯页，看到频道 chip（7×24 / 要闻 / 公司 / 环球 / 策略），每条新闻左侧是时间与频道标签、右侧是标题、摘要与来源，底部可以加载更多。

**Blocked by:** 02 — 应用外壳：五 Tab、自绘 chrome 与单列限宽。

**Status:** resolved

- [ ] 搜索页：抬升色搜索框、占位文案「代码 / 名称 / 拼音」
- [ ] 最近浏览列表显示名称与代码，点击进入详情，右侧提供直接加自选的控件
- [ ] 搜索历史以描边 chip 呈现，点击回填搜索词；保留清除历史能力
- [ ] 搜索结果行显示名称、代码与类型，并可直接切换自选状态；既有的自选切换标识保留
- [ ] 搜索防抖行为与既有一致
- [ ] 资讯页：频道 chip 取代系统分段控件，切换后列表重载
- [ ] 新闻行为「时间 + 频道标签」左列与「标题 + 摘要 + 来源」右列的两列布局
- [ ] 加载更多控件保留，既有标识与断言仍然通过
- [ ] 资讯页作为二级页面，页头显示标题与「来源 · 频道数」副标题
- [ ] 加载 / 空 / 错误三态沿用既有写法与状态语义
- [ ] 新增文案同时补齐英文

## Answer

提交 `4b09469`（`feat: redesign search and news pages`）完成了抬升色搜索框、真实最近浏览、搜索历史描边 chip、搜索结果与最近浏览的独立自选切换，以及五频道资讯 chip、两列新闻行、加载更多和二级页来源/频道数副标题。搜索继续使用既有 300ms debounce、任务取消、term 与数据源 stale guard；最近浏览来自详情页写入的 `BrowsingHistoryRecord`，不是用自选条目冒充。自选按钮独立复用 WatchlistStore 与 `watchlist.toggle.*`，不会误触详情导航。

资讯频道切换立即清除旧频道 items，再通过既有 `NewsChannelSession` 重取，并沿用 requestID/channel guard 阻止旧响应写回。新闻复合行显式合并时间、频道、标题，以及仅在真实有源时加入的摘要和来源；无源字段直接省略。`news.loadMore` 标识与行为保持，fixture 旅程实际加载到第 31 行。搜索与资讯的终态均收口到 `LoadPresentationState` 八态表达。

验证：两条新旅程及旧三市场搜索、首页资讯、自绘返回、五 Tab 搜索 interactive-pop 共 6 条组合回归全绿。Spec 0 hard findings；Standards 的八态与新闻重复判定问题已修复。既有 UserDefaults 搜索历史按“复用现有持久化、禁止新增接缝”保留，未做本票外服务重构。最终结果包 `/tmp/Finance-ticket09-full.xcresult` 为 145 项、142 通过、3 条件跳过、0 失败。调度者直接读取结果包、确认 4 文件范围与 DataSources/Services 零差异，并在 iPhone 17 Pro / iOS 26.5 上独立构建得到 `BUILD SUCCEEDED`。

实现判断：自动数据源模式下，NewsItem/NewsChannelSession 没有 feed-level provider observation，因此副标题显示真实设置值 `Automatic`，不从新闻条目推断或伪造具体来源归因。
