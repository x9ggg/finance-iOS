# 10 — 追问、结果缓存与用量控制

**What to build:** 读完结论的用户能继续问下去：四个建议问题一点就问，也能自己打字。追问的回答引用的是刚才算出来的同一批数字，而不是重新编一套。同时把钱管住——同一次运行里重进同一只股票不重复计费，送给模型的表按分层窗口截取而不是整批塞过去，第二阶段能走前缀链就不重复附表。

**Blocked by:** 06 — 曳光弹：模拟盘入口 → 代码输入 → 确认页 → 流式结论。

**Status:** resolved

**本票与 07、08、09 可并行。**

追问的上下文组装**以移植进来的实现为准**，不另起炉灶——这是规格里定下的冲突仲裁原则：实现细节从上游，安全隐私许可从本仓库共识。

- [x] 结论下方出现建议问题，点击即问；已问过的不重复出现
- [x] 底部输入条支持自由追问
- [x] 追问回答引用与主结论同一批本地计算的数值
- [x] 涉及同业比较的追问，明确说明**本次分析未纳入板块横截面数据**——不临时接入板块成分股，也不含糊其辞
- [x] 追问同样以流式呈现
- [x] 同一次应用运行内，按「代码 + 交易日 + 模型 + 决策档位」缓存第二阶段结论，重复进入不重复计费
- [x] 四个键中任意一个变化都产生新的分析——改了模型或档位必须重算
- [x] 缓存**只存内存，不落盘**
- [x] 送给模型的表按分层窗口截取；逐棒几何表默认输出最近四十行以对齐结构块窗口。全量数据仅用于计算，不用于发送
- [x] 第二阶段优先走前缀链，不重复附表，只附重算后的结构块与覆盖声明
- [x] 会话消息不持久化，离开即弃
- [x] **消解 02 号票记录的上游冲突**：移植进来的自由追问会话仍按上游原样写盘（追问记录落 JSONL），与「会话消息不持久化」的规格裁决冲突。Core 不允许逻辑改动，因此必须在集成层显式绕开该持久化路径，**不得直接启用上游写盘**；并在 Answer 中写明绕开方式
- [x] 分析留痕写入应用**缓存目录**（不进备份），密钥作为脱敏项传入
- [x] 留痕接入设置页既有的「清理缓存」，一并清除
- [x] 契约测试覆盖缓存命中与四个键各自的失效

## Comments

- 2026-08-14 主调度规划：本票不就地拆分。追问、结果缓存、用量截取、留痕清理是同一条「钱与记忆」闭环，拆开会让「会话不落盘 + 留痕进缓存」无法一起验收。07/08/09 的入口、No-Plan、折叠区不要重做。
- `/implement --effort 4`，4 名评审：
  1. 通用正确性：四个建议问题 + 自由输入、流式追问、同快照数字、同业比较明确说未纳入横截面
  2. 持久化/安全：会话消息不落盘；**不得直接启用 `FreeChatSession`**（它会写 `.followups.jsonl`）；Key 只走 `authorize`；设置只取 `coreSettings()`；调用前 HTTPS
  3. 缓存/用量：内存缓存键「代码 + 交易日 + 模型 + 决策档位」及四键失效；留痕在 Caches；「清理缓存」一并清 Agent 留痕
  4. 规格与范围：窗口/前缀链以移植 Core 的 `PromptAssembler` 为准，**不要改 Core 去补 `limit: 40`**；11 的钥匙串等级和载荷旅程不要顺手做
- 实现方必须先读：`spec.md` 的 Out of Scope 与「决策沿革」、本票、`map.md`、02–09 Comments/Answer。随后读：`FreeChatSession.swift`（`persistTurn` → `PendingWriter.appendFollowup`，**禁止直接启用**）、`AgentFollowUpSupport.swift`、`PromptAssembler.buildStage1/buildStage2`（分层窗口叙述已在 Core；几何表 `renderKlineFeatureTable(frame)` 未传 `limit: 40` 是上游现状；DeepSeek 阶段二已走前缀链 `omitKlineBlock`）、`TwoStageOrchestrator`、`AgentConversationView`（08/09 已有 No-Plan 与折叠区，追问挂在结论之后，No-Plan 也要能问）、`AgentAuthorizedStreamingClient`、`AgentCorePaths.recordsPendingDir`、`MeView` 的「清理缓存」、`AgentOutboundConfirmationStore`、`FinanceAgentOrchestrationContractTests`。
- **绕开 FreeChatSession 写盘**：在 Bridge 自建追问会话，复用上游的前缀/锚定快照思路，但走 `AgentAuthorizedStreamingClient` + 内存历史。不要改 Core 去删 `persistTurn`，也不要启用带 `PendingWriter` 的上游会话。Answer 必须写明绕开方式。
- **窗口截取**：Core 已有「近期 K40–K1 / 即时 K8–K1」叙述，以及阶段二前缀链不再附表。几何表未硬切 40 行是上游实现。本票验收「以移植实现为准」——用契约断言阶段二在前缀链提供方不重复附表；**禁止为了出 40 行去改 Core**。若发现与票面字面不完全重合，Comments 写明，不要自行变通改 Core。
- **密钥脱敏**：`coreSettings().provider.apiKey` 必须保持空。不得为了「把密钥当脱敏项」去读回明文。留痕路径继续传空 Key；真正的 Key 只出现在 `authorize` 的请求头。
- 缓存只存内存，键变任一即失效。UI 夹具下缓存命中应不再构造/调用流式客户端。
- 不要 stage 11 票据。
- 2026-08-14 实现：与票面「几何表默认最近四十行」字面不完全重合——`PromptAssembler` 只叙述「近期 K40–K1」，`renderKlineFeatureTable(frame)` 未传 `limit: 40`。未改 Core。契约 `testPrefixChainStage2OmitsKlineTables` 断言 DeepSeek 阶段二不重复附表；非前缀链提供方仍附全表，此为上游现状。

## Answer

实现提交 `afc9e2b7fe0c878f84158956c6c3cd16fbfcd9a1` 完成本票。结论 / No-Plan 下方挂四个中文建议问题与底部自由输入；已问过的 chip 不再出现。追问走 Bridge `AgentFollowUpSession`：复用稳定前缀 + 冻结 snapshot，流式走 `AgentAuthorizedStreamingClient`（夹具下走既有 replay factory），历史只在 actor 内存，离开页面即弃。

**绕开 `FreeChatSession`：** 不构造、不调用该类型。上游 `persistTurn` → `PendingWriter.appendFollowup` 会写 `.followups.jsonl`，Core 不能改。Bridge 会话强制 `provider.apiKey = ""`，Bearer 只经 `authorize`；契约断言发送后不新增 `.followups.jsonl`。

结果缓存键为 `security.id` + 日历推得的最近已收盘交易日 + `coreSettings().provider.model` + `decisionStance`。命中不再 `load`、不再 `makeClient`。设置「清理缓存」调用 `AgentCacheMaintenance.clearUserCaches()`，删除 `Caches/FinanceAgent` 并清空内存缓存。`coreSettings().provider.apiKey` 保持空，留痕 Writer 仍收空 Key。未改 Core / 数据层 / `UITestMarketProvider`，未做 11。

`/implement --effort 4`（通用正确性、持久化/安全、缓存/用量、规格/范围；skill 第五席作第二名通用评审）。本会话是子代理，无法再起 workflow/子评审；按四轴自审 0 open 后提交。

实现方设备 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）。构建 `/tmp/finance-ticket10-build.xcresult` 为 `status=succeeded`、0 error。全量 `/tmp/finance-ticket10-full.xcresult`：总计 262 / 通过 259 / 跳过 3 / 失败 0。相对 09 验收基线 251 = +9 契约 +2 UI。
