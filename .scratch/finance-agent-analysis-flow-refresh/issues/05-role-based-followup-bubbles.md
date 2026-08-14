# 05 — 角色化追问气泡与串行输入

**What to build:** 用户真正发送的内容以一致的聊天角色呈现：自由输入和推荐追问都立即成为右对齐蓝色用户气泡，AI 在左侧流式回复。输入严格串行，未问过的推荐项继续可用，离开页面后不保留旧对话。

**Blocked by:** 08 — 01–03 审查修复门禁（执行顺序前置）.

**Status:** resolved

## Comments

- 2026-08-14 — Claimed for implementation after ticket 04 acceptance commit `8cd4bb3`. Scope is role-based follow-up rendering, serial composer state, suggestion consumption, and retry without duplicate user bubbles.

## Answer

Resolved on 2026-08-15. Implementation `9b834ed`, test-journey additions `c22eb8d` and `593ec32`, and iPhone Air stability fix `ed898606cbbf08df573c836561d44e1a816eabc6` deliver shared typed/suggested user bubbles, leading assistant streaming, serial composer state, consumed-suggestion behavior, retry integrity, and stable accessibility roles without changing Core, safety gates, or Repository/Provider boundaries.

Independent read-only acceptance: **PASS, 0 open findings**. On iPhone Air (iOS 26.5; `C3415024-7575-481B-93EB-D1723775456F`), follow-up contracts passed 16/16 and the real typed-send then suggested-send UI journey passed 1/1 twice. Results: `/tmp/finance-refresh-ticket05-independent-contract-1786723065.xcresult`, `/tmp/finance-refresh-ticket05-independent-ui-1786723110.xcresult`, `/tmp/finance-refresh-ticket05-independent-ui-rerun-1786723194.xcresult`. The keyboard handling preserves an actual tap on the app send button and is used only to keep subsequent content visible. `Finance/Resources/Localizable.xcstrings` remains user-owned, unmodified by the candidates, SHA-256 `6098283a1390cce4eafdc92487c8f026084434d5b80a9d532677de1382911ca6`.

- [x] 手动发送的非空文本立即显示为右对齐蓝色圆角用户气泡。
- [x] 点击任一推荐追问后，该文案通过同一用户消息渲染路径成为右侧气泡。
- [x] 股票选择和自动开始分析不生成伪造的用户消息。
- [x] AI 回复保持左对齐，并在对应用户气泡下方按现有流式能力逐步出现。
- [x] 用户气泡最大宽度小于页面宽度，长文本自然换行，尾部边缘靠近页面安全边距。
- [x] 基础分析未完成时输入区可见但禁用；得到阶段结论或阶段一/阶段二 No-Plan 后启用。
- [x] AI 正在回答时输入和发送按钮保持可见但禁用，任一时刻最多一个基础分析或追问请求。
- [x] 已发送的推荐项从按钮集合消失；未发送项在流式回答完成后重新出现。
- [x] 阶段一或阶段二 No-Plan 仍允许追问；少于 20 根且没有基础模型诊断时继续禁用追问。
- [x] 同业比较追问继续明确说明本次分析未纳入板块横截面数据。
- [x] 所有追问继续使用同一冻结 AnalysisSnapshot，且不启用会写盘的自由聊天路径。
- [x] 追问失败时用户气泡保留，错误/重试反馈不得重复插入同一用户消息。
- [x] 用户气泡、AI 流式区、推荐项、输入和发送按钮具有稳定无障碍标识与角色标签。
- [x] UI 旅程必须真实发送一次自由文本并点击一次推荐问题，断言用户气泡靠右、AI 回复靠左、已问推荐项消失。
