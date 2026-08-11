# 11 — 其余市场工具页重绘

**What to build:** 首页工具行剩下的三个入口——涨跌统计、资金流排行、可转债——换上新样式，让工具行里每一个入口通向的页面都属于同一套设计，不再出现「点进去还是旧界面」的断层。

**Blocked by:** 04 — 首页（工具行是这三页的入口）。

**Status:** resolved

- [ ] 涨跌统计：上涨/平盘/下跌三格计数、涨跌比例条、涨停与跌停计数、涨跌分布直方图，全部按新令牌重绘
- [ ] 涨跌统计页此时**仍保留**沪深港通资金卡（其下线由 12 号票负责，以便单独回退）
- [ ] 资金流排行：排序方式从系统分段控件改为 chip；行显示名称、代码、价格、涨跌幅、主力净额（按方向着色）与占比；既有的页面标识保留
- [ ] 可转债：行显示名称、代码、价格、涨跌幅，次行给出正股、转股价、转股价值与溢价率；待上市条目沿用既有语义
- [ ] 三页均沿用既有的加载 / 空 / 错误三态写法与状态语义
- [ ] 三页取数仍经既有的统一 Repository 边界
- [ ] 新增文案同时补齐英文

## Answer

提交 `2a1e026`（`feat: redesign market statistics and flows`）完成了涨跌统计的三格计数、比例条、涨跌停、分布直方图和沪深港通资金卡重绘；资金流排行的稳定 ASCII sort chip、密排行与 generation 防旧响应；以及可转债的两行真实字段与待上市语义。三页继续通过统一 Repository 取数、保留既有状态和稳定标识，DataSources/Services 无差异。

沪深港通卡在本票明确保留，含 `market-stats.hsgt`、真实值留空和错误重试的 VoiceOver 可达性；其下线严格留给 12。资金流 capability 在 fixture 中为真实 unsupported，因此 UI 旅程验证 chip、状态和无伪数据空态，而不修改 fixture 伪造排行行。可转债只有业务语义明确的未上市条目显示“待上市”，其余缺字段直接省略，不填 0 或 `--`。

验证：Spec/Standards 双轴均为 0 actionable。修复了 chip 中文 raw-value ID、HSGT retry VoiceOver、`跌停` 英文和父容器覆盖 fund-flow `load.state` 的问题；清旧行是本票硬要求，且 fixture 有数据行建议因禁止改数据层/伪造数据正式撤回。最终结果包 `/tmp/finance-ticket11-full-20260811-1317.xcresult` 为 147 项、144 通过、3 条件跳过、0 失败（FinanceTests 119 通过，UI 28 通过）。调度者直接读取结果包、确认仅 3 个授权文件与数据层零差异，并在 iPhone 17 Pro / iOS 26.5 上独立构建得到 `BUILD SUCCEEDED`。

实现判断：发生失败刷新且已有观测值时，沿用 `LoadPresentationState` 的 stale-while-revalidate 优先级；保留真实 stale/cache 行而不以错误覆盖已有事实。
