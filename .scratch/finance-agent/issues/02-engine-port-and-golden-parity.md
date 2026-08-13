# 02 — 引擎移植与黄金样本对拍

**What to build:** 两阶段 K 线分析引擎在 iOS 上跑起来，并且**算出来的数与参考实现逐字段一致**。这一票不产生任何界面——它的验收物是一组对拍测试：喂同一批 K 线，Swift 侧算出的指标、逐棒几何、结构辅助块与程序预填节点，必须与参考 Python 实现的机器可读输出完全吻合。没有这个保证，后面所有票都建立在一个"看起来像"的算法上。

**Blocked by:** 01 — 许可证与移植来源声明。

**Status:** claimed

**本票是全功能唯一规模不可预估的一张。** 若移植过程中编译错误规模失控，允许就地拆为「2a 编译通过」与「2b 对拍测试」两票；但优先按一张票推进，因为"能编译但算错"没有验收价值。

移植范围见规格的「移植范围与边界」。要点：分析层全部文件、数据质量闸门、交易日历、承载分析运行与留痕的必需类型、序列身份类型，以及全部提示词文本资源。行情适配器、回放引擎、预测评估、跟踪会话、macOS 视图层一律不移植。

- [ ] 建立 Agent 专属目录树，内部分为 Core（移植代码）、Bridge、Views、Resources 四层；**移植代码与本仓库代码物理隔离**
- [ ] 提示词与策略语料以**目录引用**方式加入工程，运行时按文件名读取——上游更新语料时不需要编辑工程文件
- [ ] Core 层只做**机械重命名**：上游的应用设置聚合类型与本仓库既有全局设置类型同名，重命名上游侧及其引用文件。**不接受任何逻辑改动**
- [ ] 重命名清单写入本票 Answer，供日后与上游对账
- [ ] 引擎的指标计算、逐棒几何、结构辅助块、程序预填节点在 iOS target 下编译通过
- [ ] 黄金样本对拍测试：以参考实现的机器可读输出为基准，逐字段比对指标、逐棒几何全部列、结构辅助块、程序预填节点
- [ ] 对拍必须覆盖边界：指标预热期的空值位置、零幅棒、包含关系压过趋势棒的判定优先级、五信号投票的净胜票门槛、方向判定为中性的情形
- [ ] 记录 Core 层与上游的差异清单（应当只有重命名）

## Comments

- 2026-08-13 调度指派：`gpt-5.6-sol` / `ultra`。本票同时触及 24+ 个 Core 文件、工程资源接入与 Swift/Python 黄金样本对拍；机械重命名和禁改逻辑的边界判断密集，任一数值偏差都会污染后续全部分析结论，且需要同时掌握上游 Swift、参考 Python、iOS target 与测试约定，因此采用前沿编码模型与最高推理强度。
- 2026-08-13 实施阻断核查：规格指定的 `kline-two-stage-analysis` skill 及其 `SKILL.md` / `references/FEATURES.md` / `references/CONTRACTS.md` / `references/PROMPTING.md` / `scripts/features.py` 在 `/Users/nineofour/.codex`、`/Users/nineofour/.agents`、`/Users/nineofour/MyProject` 和全部 `/Users/nineofour` 路径查找中均不存在；Spotlight 以目录名和全文名称查找也无结果。
- 2026-08-13 可用的 Python 权威实现无法对上不改逻辑的 Swift 上游。`FA_desktop` `b4ef040` 的 `AI/DecisionNodes.swift` 使用 EMA 5 棒斜率、10 棒重心/趋势棒与「多空净胜 2 票」门槛，Always-In 以 8 棒趋势棒占比 0.5 判定；`FA_s/PA_Agent` `d1dca60` 的 `pa_agent/ai/decision_nodes.py` 使用 EMA 10 棒斜率、8/20 棒加权重心和 score ±3 门槛，Always-In 以 EMA 同侧加权占比 0.65/0.70 及双窗口门控判定。两者输出的节点 `answer` / `branch` / `bar_range` / `reason` 契约均不同，无法产出「程序预填节点逐字段一致」的黄金基准。修改 Swift 使其对齐 Python 会违反「Core 只允许机械重命名」硬约束；由 Swift 反生 Python 期望值则是禁止的自证式基准。因此未复制任何生产源码，等待人工指定正确的 Python/skill 版本或裁决哪个算法为准。
- 2026-08-13 人工补充权威来源：`/Users/nineofour/FA_Skill/.claude/skills/kline-two-stage-analysis/`。主调度已完整读取 `SKILL.md`、三份 references 与 `scripts/features.py`；该参考实现与 FA_desktop 的 EMA5/近10棒/净胜2票/近8棒趋势占比口径一致，原阻断解除。`FEATURES.md` 明示 pullback 最近枢轴与 FA_desktop 旧枢轴实现的已知差异；实施时不得修改 Core 逻辑，须采用文档给出的 Swift 兼容口径生成对应黄金预期并把差异写入对账清单。
- 2026-08-13 实施与上游对账：建立 `Finance/Agent/{Core,Bridge,Views,Resources}` 四层；Core 共 32 个 Swift 文件，提示词目录为 29 个 `prompts` 文件与 23 个 `prompts_internal` 文件，均与 `FA_desktop` 提交 `b4ef0407fc511e8ba2167818940a4b9a533a6170` 对账。完整机械重命名为 `AppSettings → AgentCoreSettings`、`AppPaths → AgentCorePaths`、`Indicators/Indicators.swift → AgentIndicators/AgentIndicators.swift`、`DataSourceError → AgentDataSourceError`；`Scripts/verify_finance_agent_core_port.sh` 反向还原后逐文件及逐目录字节比较通过，未发现其他 Core 差异。未移植行情适配器、回放、预测评估、模型对比、跟踪会话或 macOS UI，`Finance/DataSources/` 与 `Finance/Services/` 无改动。
- 2026-08-13 黄金基准：`Scripts/generate_finance_agent_golden.py` 直接执行 SHA-256 为 `f1dd1b7986f81fa6dbc30bf2fbd17eb7631890fa6f4cc038a738ebf2d487e2b5` 的权威 `scripts/features.py`，生成 5 组机器可读样本并逐字段覆盖指标、16 列逐棒几何、23 字段结构块、程序特征与程序节点。生成器只在内存中把已知 pullback 差异切到文档指定的 Swift 兼容口径：参考默认最近枢轴 `[0]`（两组非平盘样本分别为 `0/0`、`0.429/0`），黄金预期使用 FA_desktop 最旧枢轴 `[-1]`（分别为 `0/39`、`4.254/39`）；Swift Core 未改。重新生成并与入库 JSON 字节比较通过。终审发现仅测 `2:0 → bullish` 与 `0:0 → neutral` 无法防住阈值误降为 1，已按 TDD 补入权威 Python 生成的 `1:0 → neutral` 与 `0:1 → neutral` 对称下界样本。
- 2026-08-13 TDD 与验证：黄金测试在 Core 未移植时先因缺少引擎类型而红；完成后聚焦测试 3/3 通过（含提示词目录按文件名运行时读取）。独立 iPhone 17 Pro Debug 构建成功；补齐净胜门槛下界样本后在同一基线设备重跑默认 `Finance` scheme，全量结果包 `/tmp/finance-ticket02-final-full-iphone.xcresult`：总计 153、通过 150、跳过 3、失败 0、预期失败 0。此前误选 iPad A16 的探索性全量运行为 152/142/3/7，失败均是本票未触及的既有 UI 屏幕形态/边缘滑动用例；改回票 01 的 iPhone 17 Pro 基线后全绿。
- 2026-08-13 相邻票记录（本票未顺手实施）：03 负责 `AppSettings.repository` K 线映射与数据质量接线，04–05 负责持久设置、钥匙串与连接测试。上游 `FreeChatSession` 仍按原样包含 `.followups.jsonl` 写盘，而最终规格要求会话消息不持久化；Core 不允许逻辑改动，因此把该冲突留给 10 的追问集成显式消解，不能直接启用上游持久化路径。
