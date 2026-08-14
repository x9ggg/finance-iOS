# Finance Agent map

Context: [spec.md](spec.md)

引擎来源：`FA_desktop`（GPL-3.0，唯一版权人 nineofour）的分析层，由版权人重新许可为 Apache-2.0 移植入库。
算法规格：`kline-two-stage-analysis` skill。
界面来源：Claude Design 项目 `6fbf4fac-d423-403c-b52f-ada00ae8a949` / `Finance 新版原型.dc.html`。

06 是曳光弹：它之前串行，它之后 07–10 四票可并行。

| Ticket | Blocked by | Status | Context |
| --- | --- | --- | --- |
| [01 — 许可证与移植来源声明](issues/01-licence-and-provenance.md) | — | resolved | [交付与独立验收记录](issues/01-licence-and-provenance.md#answer)：Apache-2.0、来源/重新许可、漂移控制；150 总计 / 147 通过 / 3 跳过 / 0 失败 |
| [02 — 引擎移植与黄金样本对拍](issues/02-engine-port-and-golden-parity.md) | 01 | resolved | [交付与独立验收记录](issues/02-engine-port-and-golden-parity.md#answer)：32 个 Core 文件机械移植 + 权威 Python 全字段黄金对拍；153 总计 / 150 通过 / 3 跳过 / 0 失败 |
| [03 — K 线映射与数据质量闸门](issues/03-kline-mapping-and-quality-gate.md) | 02 | resolved | [交付与独立验收记录](issues/03-kline-mapping-and-quality-gate.md#answer)：精确 120 根已收盘分析窗、三市场日历与全问题码契约；179 总计 / 176 通过 / 3 跳过 / 0 失败 |
| [04 — 智能分析设置与凭据存储](issues/04-smart-analysis-settings-and-credentials.md) | 02 | resolved | [交付与独立验收记录](issues/04-smart-analysis-settings-and-credentials.md#answer)：Provider 权威设置、HTTPS 模型清单与本机 Keychain 边界；205 总计 / 202 通过 / 3 跳过 / 0 失败 |
| [05 — API Key sheet 与测试连接](issues/05-api-key-sheet-and-connection-test.md) | 04 | resolved | [交付与独立验收记录](issues/05-api-key-sheet-and-connection-test.md#answer)：空草稿安全输入、真实 HTTPS 连接测试与 Keychain 覆盖保存；214 总计 / 211 通过 / 3 跳过 / 0 失败 |
| [06 — 曳光弹：入口 → 代码输入 → 确认页 → 流式结论](issues/06-tracer-first-end-to-end-analysis.md) | 03, 05 | resolved | [交付与独立验收记录](issues/06-tracer-first-end-to-end-analysis.md#answer)：模拟盘入口到流式结论、authorize 流式桥、编排契约；231 总计 / 228 通过 / 3 跳过 / 0 失败 |
| [07 — 其余四处入口与个股详情直达](issues/07-remaining-entries-and-detail-shortcut.md) | 06 | resolved | [交付与独立验收记录](issues/07-remaining-entries-and-detail-shortcut.md#answer)：其余入口 + 详情直达 + SearchView 选股；236 总计 / 233 通过 / 3 跳过 / 0 失败 |
| [08 — No-Plan 三来源与降级路径](issues/08-no-plan-sources-and-degradation.md) | 06 | resolved | [交付记录](issues/08-no-plan-sources-and-degradation.md#answer)：三来源卡 + 零调用/wait 短路专测 + UI 层改写 diff；246 总计 / 243 通过 / 3 跳过 / 0 失败 |
| [09 — 分析依据折叠区](issues/09-analysis-basis-disclosure.md) | 06 | resolved | [交付记录](issues/09-analysis-basis-disclosure.md#answer)：六块原生证据进默认折叠区 + 16 列自身横向滚；251 总计 / 248 通过 / 3 跳过 / 0 失败 |
| [10 — 追问、结果缓存与用量控制](issues/10-followups-caching-and-budget.md) | 06 | resolved | [交付记录](issues/10-followups-caching-and-budget.md#answer)：追问绕开 FreeChatSession + 四键内存缓存 + 清理留痕；262 总计 / 259 通过 / 3 跳过 / 0 失败 |
| [11 — 收口：文档、无障碍、架构门禁与全量验收](issues/11-docs-gates-and-final-acceptance.md) | 01–10 | resolved | [交付记录](issues/11-docs-gates-and-final-acceptance.md#answer)：文档收口 + WhenUnlocked 钥匙串 + 载荷旅程；267 总计 / 264 通过 / 3 跳过 / 0 失败 |

## 依赖图

```
01 ──▶ 02 ──┬──▶ 03 ──┐
            └──▶ 04 ──▶ 05 ──┴──▶ 06 ──┬──▶ 07 ──┐
                                        ├──▶ 08 ──┤
                                        ├──▶ 09 ──┼──▶ 11
                                        └──▶ 10 ──┘
```

关键路径 `01 → 02 → 04 → 05 → 06 → (任一) → 11` 共 7 步。

## 人工核验停靠点

- **02 之后**：移植保真度定调。对拍测试是后续全部结论正确性的唯一硬保证，此时纠偏成本最低。
- **06 之后**：第一条端到端路径跑通。管线节奏、流式呈现、确认页措辞在此定型，07–10 全是它的复用。

## 测试接缝

- **接缝 A（UI 旅程，fixture 驱动）**：既有机制扩展一个 Agent 夹具开关注入回放式流式客户端。只验可达性与呈现。
- **接缝 B（领域契约）**：K 线映射与数据质量闸门、黄金样本对拍、凭据存储。
- **上游自带注入点**：引擎的流式客户端协议——落在「数据离开设备」的边界上，承担全部编排行为承诺。**不是新接缝。**
- **架构门禁**：既有源码级断言的最小扩展，由 11 号票统一施加。

新增测试接缝：**0**。
