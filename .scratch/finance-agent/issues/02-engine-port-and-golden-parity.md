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
