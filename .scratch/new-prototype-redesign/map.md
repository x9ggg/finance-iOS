# 新版原型改版 map

Context: [spec.md](spec.md)

原型来源：Claude Design 项目 `6fbf4fac-d423-403c-b52f-ada00ae8a949` / `Finance 新版原型.dc.html`

分支：`feat/proto-redesign`。串行执行，每票一个提交。

| Ticket | Blocked by | Status | Context |
| --- | --- | --- | --- |
| [01 — 设计令牌与外观切换](issues/01-design-tokens-and-appearance.md) | — | resolved | expand 步：深浅双套令牌 + 外观偏好；旧界面结构不动；[验收记录](issues/01-design-tokens-and-appearance.md#answer) · `b0e620b` |
| [02 — 应用外壳：五 Tab、自绘 chrome 与单列限宽](issues/02-app-shell-and-custom-chrome.md) | 01 | resolved | **定调点，完成后人工核验**；[验收记录](issues/02-app-shell-and-custom-chrome.md#answer) · `1e9ff19` |
| [03 — 模拟盘：账户、下单面板与撮合](issues/03-paper-trading-account.md) | 02 | resolved | 唯一的新领域逻辑；行为承诺由领域契约测试承担；[验收记录](issues/03-paper-trading-account.md#answer) · `5c87f3e` |
| [04 — 首页](issues/04-home-page.md) | 02 | resolved | 建立走势线慢刷新轨道；[验收记录](issues/04-home-page.md#answer) · `ecc6b55` |
| [05 — 自选页](issues/05-watchlist-page.md) | 02, 04 | resolved | 已由 `b92faf7` 完成；见工单 Answer |
| [06 — 市场页](issues/06-markets-page.md) | 02 | resolved | 已由 `22f69a3` 完成；见工单 Answer |
| [07 — 设置页](issues/07-settings-page.md) | 01, 02 | resolved | 已由 `b1f6cdf` 完成；原人工停靠按用户指示取消 |
| [08 — 个股详情页](issues/08-stock-detail-page.md) | 02, 03 | resolved | 已由 `bb8a700` 完成；见工单 Answer |
| [09 — 搜索与资讯页](issues/09-search-and-news-pages.md) | 02 | resolved | 已由 `4b09469` 完成；见工单 Answer |
| [10 — A 股工具页](issues/10-a-share-toolkit-pages.md) | 02 | resolved | 已由 `83f89d5` 完成；见工单 Answer |
| [11 — 其余市场工具页重绘](issues/11-remaining-market-tool-pages.md) | 04 | resolved | 已由 `2a1e026` 完成；HSGT 保留至 12 |
| [12 — 下线 AH 比价与沪深港通](issues/12-retire-ah-and-hsgt.md) | 11 | resolved | 已由 `b566795` 完成；数据层契约保留，见工单 Answer |
| [13 — 收口：门禁、文档与全量验收](issues/13-gates-docs-and-final-acceptance.md) | 01–12 | resolved | 已由 `dc4797a` 完成；见工单 Answer |

## 人工核验停靠点

- **02 之后**：外壳定调（自绘标签栏、页头节奏、限宽策略、字号锁）——此时纠偏成本最低
- **07 之后**：四个根页面完成，密排表格的行高、列宽与发丝线节奏定型，二级页全是它的复用

## 测试接缝

- **接缝 A（UI 旅程，fixture 驱动）**：外壳、导航、版式、列表交互、模拟盘面板可达性
- **接缝 B（领域契约）**：模拟账户的撮合、费用、记账、持久化——含挂单激活
- **架构门禁**（既有源码级断言的最小扩展，非行为测试）：13 号票统一施加

不新增测试接缝。
