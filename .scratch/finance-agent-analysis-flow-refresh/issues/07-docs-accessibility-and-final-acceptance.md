# 07 — 领域契约、可访问性与完整视觉验收

**What to build:** 前六张票完成后，仓库对 Finance Agent 的描述、保护边界和验收证据与新行为完全一致。用户能通过 VoiceOver 和 Dynamic Type 使用重构页面，批准设计在 iPhone Air 上得到视觉核验，默认离线测试最终一次性证明整套功能可以交付。

**Blocked by:** 04 — 3×3 指标摘要与几何特征标签; 05 — 角色化追问气泡与串行输入; 06 — 失败边界重试与设置修复路径.

**Status:** resolved

- [ ] 领域词表明确区分非阻断数据质量诊断、阶段一闸门和阶段二安全闸门，不再声称所有数据质量问题都会在模型前短路。
- [ ] 架构文档记录 Bridge 的新路由边界、20 根模型前提、Repository 短时缓存保留及跨页面分析结果不恢复。
- [ ] 原 Finance Agent 规格和已解决票据继续作为历史证据，不被关闭或改写成从未存在；新规格的覆盖关系保持清楚。
- [ ] 文档明确每次重新进入会再次调用符合条件的模型阶段，可能产生新的模型费用。
- [ ] 所有新增管线行、诊断、指标、标签、气泡、推荐项、重试和设置操作具备稳定无障碍标识与可理解标签。
- [ ] VoiceOver 阅读顺序遵循页头、管线、指标、诊断/结论、对话、输入区的视觉顺序。
- [ ] Dynamic Type 和长中英文文案不会造成页面横向滚动、关键控件重叠或发送按钮不可达。
- [ ] 界面外壳文案完成现有语言支持；模型分析正文继续遵守既有中文输出契约。
- [ ] 架构门禁证明 Views 不构造模型传输、不拼接 Provider 地址、不绕过 Repository。
- [ ] Core 黄金对拍和既有安全契约保持不变，未为本功能修改 Core 算法。
- [ ] iPhone Air 模拟器截图与批准设计逐项核对页头、卡片层级、发丝线、状态颜色、3×3 指标、标签、右侧用户气泡、底部输入区和 Tab Bar 隐藏。
- [ ] 每张前置票的定向测试证据均存在且通过；不得用最终全量测试替代缺失的票级验收。
- [ ] 只有 01–07 全部实现并完成独立定向验收后，才运行一次默认离线 Finance 全量测试。
- [ ] 最终验收记录总数、通过、跳过、失败、预期失败、设备和结果包，并说明 live Provider 测试未纳入默认门禁。
- [ ] 发布前确认没有覆盖或夹带与本功能无关的既有工作区改动。

## Acceptance-finding fix handoff — 2026-08-15

- 修复提交：`0b0ccebf914aa72c316ca7ce3d74feb52d16a7b6`（分支上的实际提交）；它取代 amend 前的 `2c5d9c0693efd26f0b7159f9bc34a673484a5dda` 引用。`AgentAnalysisPipelineCard` 的模型行现在把实际配置模型直接暴露为 VoiceOver/XCTest label，以“模型”提示补充语义，稳定 identifier 保持不变。
- 定向 UI：`FinanceLaunchUITests/testAnalysisPipelineShowsFiveStepsAndDisablesComposerDuringRun`，1/1 passed，iPhone Air / iOS 26.5，设备 `C3415024-7575-481B-93EB-D1723775456F`；结果包：`/tmp/finance-refresh-ticket07-fix-ui.xcresult`。
- `Finance/Resources/Localizable.xcstrings` 未触碰，SHA-256 仍为 `6098283a1390cce4eafdc92487c8f026084434d5b80a9d532677de1382911ca6`；既有 `Finance.xcodeproj/project.pbxproj` 工作区改动保持未暂存。
- 本记录仅为修复交接，未标记 resolved、未更新 map；待独立只读验收确认 0 open findings。

## Answer

Resolved 2026-08-15. Directional acceptance passed: 17/17 architecture/docs and 3/3 iPhone Air UI tests, 0 open findings (`/tmp/ticket07-reaccept-unit.xcresult`, `/tmp/ticket07-reaccept-ui.xcresult`). The earlier default offline Finance bundle after `79853f8774657f49a5d113c83744534216fa7898` recorded **294 total / 291 passed / 3 skipped / 0 failed / 0 expected failures**, but it was run from a dirty workspace and is historical evidence only, not clean-commit release proof. Live Provider was not run. Ticket 04–07 directional acceptance evidence is recorded in their Answers. User-owned `Finance/Resources/Localizable.xcstrings` was never staged or committed and remains SHA-256 `6098283a1390cce4eafdc92487c8f026084434d5b80a9d532677de1382911ca6`.
