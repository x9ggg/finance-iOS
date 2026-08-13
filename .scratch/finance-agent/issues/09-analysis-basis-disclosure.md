# 09 — 分析依据折叠区

**What to build:** 想深究的用户能看到模型看到的全部东西：K 线数据表、逐棒几何特征表、结构辅助块、程序预填节点，以及阶段一与阶段二的两条决策轨迹。这些收在一个默认折叠的「分析依据」区里——不打开就不占地方，打开了每张表在自己的容器里横向滚动，页面本身永远不横向滚。逐棒几何有十六列，把它塞进一块 402 点宽的屏幕是本票的主要难点。

**Blocked by:** 06 — 曳光弹：模拟盘入口 → 代码输入 → 确认页 → 流式结论。

**Status:** resolved

**本票与 07、08、10 可并行。**

这是把「程序权威」从口号变成可核对事实的地方：用户能亲眼比对模型的说法与几何表的裁定。

- [x] 对话页默认只呈现管线步骤、结论与追问；表与轨迹全部收进折叠区
- [x] 折叠区包含：K 线数据表、逐棒几何特征表、结构辅助块、程序预填节点、阶段一决策轨迹、阶段二决策轨迹
- [x] 每张宽表在**自身容器内横向滚动**；页面本身不横向滚动
- [x] 数值沿用既有设计令牌的等宽数字与按位对齐
- [x] 行间使用发丝线分隔，密排，不用卡片
- [x] 涨跌方向的呈现经既有涨跌配色约定路由，并保留正负号——不只靠颜色
- [x] 决策轨迹显示节点编号、问题、裁定、依据与所引 K 线区间
- [x] 程序预填的节点与模型输出的节点在视觉上可区分
- [x] 折叠区在深浅两套外观下均可读
- [x] 折叠区内控件具备无障碍标签与稳定标识；宽表对辅助技术可导航
- [x] UI 旅程测试覆盖折叠区可展开、宽表在自身容器内滚动

## Comments

- 2026-08-14 主调度规划：本票不就地拆分。它是「程序权威可核对」的单一呈现切片——六块证据进默认折叠区。拆开会让 16 列宽表与折叠节奏失去一起验收的意义。07 入口、08 三来源卡、10 追问都不在本票。
- `/implement --effort 4`，4 名评审：
  1. 通用正确性：折叠区含 K 线表、逐棒几何、结构块、程序节点、阶段一/二轨迹；默认折叠；程序预填节点与模型节点可区分
  2. 窄屏布局：16 列几何表在**自身容器内**横向滚，页面本身永不横向滚；等宽数字 + 发丝线密排；涨跌走 `UpDownColor` 且保留正负号；深浅两套可读
  3. 测试/无障碍：UI 旅程覆盖展开 + 宽表自身滚动；稳定 identifier；宽表对辅助技术可导航；不新增接缝；禁止加长 `UITestMarketProvider`
  4. 规格与范围：不要把 Core ASCII 表当唯一 UI；不要做 10 追问芯片；不要重做 08 No-Plan；不要改 Core
- 实现方必须先读：`spec.md` 的 Out of Scope 与「决策沿革」、本票、`map.md`、02–08 的 Comments/Answer。随后读：`AgentConversationView.swift`（08 已有管线/流式/诊断/No-Plan/改写/结论标；折叠区加在这些之外，默认不要把表铺满屏幕）、`AgentNoPlanCard.swift`、`AnalysisSnapshot` / `asKlineFrame()`、`KlineTableRenderer`、`KlineFeatures.computeKlineGeometryFeatures`（16 列：序号/类型/实体比/上影比/下影比/收盘位置/Range/ATR/EMA关系/与前棒重叠/ii-iii/ioi/微双/缺口/EMA缺口数/近5突破/后续）、`MarketFeatures` 结构块、`DecisionNodes.programGateNodes`（`program_filled`）、`gate_trace`（阶段一/二决策轨迹：node_id / question / answer / reason / bar_range）、`DesignTypography.number`、`UpDownColor`、`AppHairlineDivider`、`FinanceLaunchUITests.swift`、`AgentUITestFixtures`。
- 对话页需要在分析结束后**留住 snapshot + outcome**，折叠区从这两份内存数据渲染。不要为了展示去改 Core，也不要再打一轮模型。
- 不要用 `KlineTableRenderer.render*` 的纯文本当唯一呈现——那是给模型看的 ASCII。界面要做成原生表：等宽数字、发丝线、容器内横向滚。
- 追问槽是 10 的活。默认「只呈现管线、结论与追问」里的追问此时可以空着；不要提前做芯片。
- 2026-08-14 实现交接：本票只做分析依据折叠区与 16 列原生宽表。未改 `Finance/DataSources/`、`Finance/Services/`、`Finance/Agent/Core/`，未加长 `UITestMarketProvider`。`project.pbxproj` 仅 4 行注册 `FinanceAgentBasisDisclosureTests.swift`。
  - 分析结束后对话页留住 `outcome.snapshot` + `AnalysisOutcome`，折叠区从内存 `AgentBasisDisclosure.make` 渲染，不再调模型。
  - 六块：`asKlineFrame()` K 线表、`computeKlineGeometryFeatures` 16 列、`computeSimpleMarketFeatures` 结构块、`programGateNodes`（`program_filled`）、`stage1.gate_trace`、`stage2.decision_trace`（空则回退 `gate_trace`）。不用 `KlineTableRenderer.render*` 当唯一 UI。
  - 宽表在自身 `ScrollView([.horizontal, .vertical])` + 页宽锁定，页面不横向滚。等宽 `DesignTypography.number`、发丝线、`UpDownColor` + 正负号。程序/模型徽章可区分。
  - 标识：`agent.basis.disclosure` / `.kline` / `.geometry` / `.structure` / `.program-nodes` / `.stage1-trace` / `.stage2-trace`。
  - 夹具只扩 `AgentUITestFixtures` 轨迹样例。UI：`testAgentConversationBasisDisclosureExpandsAndScrollsWideTableInsideContainer`。
  - 10：未做追问芯片/输入条，未开 `FreeChatSession`，未做结果缓存。确认键仍是 `finance.agent.outbound.confirmed`。08 No-Plan 语义未改。
- 2026-08-14 实现方全量（iPhone 17 Pro，iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）：构建 `/tmp/finance-ticket09-build.xcresult` `status=succeeded`；全量 `/tmp/finance-ticket09-full.xcresult` **总计 251 / 通过 248 / 跳过 3 / 失败 0**，`result=Passed`。相对 08 独立验收 246 = +4 呈现契约 +1 UI。

## Answer

实现提交 `545ae7b4c5953ef66ea78ba4f961dcabd63265dc` 完成本票。对话页在分析结束后留住 `AnalysisSnapshot` + `AnalysisOutcome`，默认折叠的「分析依据」从内存渲染六块原生证据：K 线表、16 列逐棒几何、结构辅助块、程序预填节点、阶段一 `gate_trace`、阶段二 `decision_trace`。宽表在自身容器内横向滚动，页面不横向滚。数值走 `DesignTypography.number`，行间发丝线，涨跌经 `UpDownColor` 并保留正负号。程序预填与模型节点用 `program_filled` 徽章区分。未改 Core / 数据层 / `UITestMarketProvider`，未做 10 追问，未重做 08。

`/implement --effort 4`（通用正确性、窄屏布局、测试/无障碍、规格/范围；skill 第五席作第二名通用评审）。本会话是子代理，无法再起 workflow/子评审；按四轴自审 0 open 后提交。首轮修了 body 内重复计算几何、跨区重复 node identifier、阳阴列误当数值对齐。

实现方设备 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）。构建 `/tmp/finance-ticket09-build.xcresult` 为 `status=succeeded`、0 error。全量 `/tmp/finance-ticket09-full.xcresult`：总计 251 / 通过 248 / 跳过 3 / 失败 0。`Scripts/validate_project_identity.sh` 通过；`Scripts/verify_finance_agent_core_port.sh` 通过；`git diff 0c5592d -- Finance/DataSources Finance/Services Finance/Agent/Core Finance/DataSources/UITestMarketProvider.swift` 为空。相对 08 验收基线 246 = +4 呈现契约 +1 UI。
