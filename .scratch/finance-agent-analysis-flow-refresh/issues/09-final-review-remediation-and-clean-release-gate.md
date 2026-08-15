# 09 — 最终复审修复与干净提交态发布门禁

**What to build:** 修复 04–07 最终复审发现的分层、本地化、Dynamic Type、标签语义、错误恢复、测试目标和验收溯源缺口；最终必须从干净的已提交代码运行验收，不能再用未提交的 Xcode 工程重写证明可发布性。

**Blocked by:** 07 — 领域契约、可访问性与完整视觉验收.

**Blocks:** Finance Agent analysis-flow refresh release.

**Status:** ready-for-agent

- [ ] 先处理工作区污染：04 开始前 `Finance.xcodeproj/project.pbxproj` 是干净的，当前 264+/279−、`objectVersion 55 → 70` 的未提交重写不是用户基线；只允许恢复到 `HEAD` 后加入本票确需的最小工程引用，不得提交整份 Xcode 自动重排。
- [ ] 将 `AgentDeterministicSummaryView` 和所有 SwiftUI 展示逻辑从 `Finance/Agent/Bridge` 移到 `Finance/Agent/Views`；Bridge 只保留冻结快照到类型化确定性摘要的投影。
- [ ] 摘要 metric/tag 不在 Bridge 保存中文展示字符串；使用类型化 kind / semantic / event identity，由 Views 负责本地化、格式化、颜色和无障碍文案。
- [ ] 现有 catalog key 不得通过 `Text(runtimeString)` 绕过本地化；为“本地指标摘要”、不可用值、输入禁用态、管线摘要、设置修复、用户/AI 消息等所有新增 chrome 与 VoiceOver 文案补齐现有语言资源。
- [ ] `upper_third`、`range_high` 等 Core/Bridge 内部 token 不得直接出现在用户界面；区位、结构、H/L、铁丝网与突破/回测/失败事件均映射为本地化展示语义。
- [ ] 本地化文件存在用户未提交改动；只能提交本票新增 key 的最小精确 hunk，不得格式化、重排、整体暂存或夹带用户 hunk，并在提交前后核对用户原有 key/diff 仍存在。
- [ ] 摘要、管线、气泡、推荐项和 composer 改用可随 Dynamic Type 缩放的语义字体或等价缩放方案；在 accessibility 字号下仍能换行，页面不横向扩张，发送按钮可达。
- [ ] 特征标签携带 bullish / bearish / neutral 等类型化视觉语义，并通过应用既有红绿配置与中性色令牌渲染；不得让多、空、中性标签全部使用相同颜色。
- [ ] 删除仅供测试读取、生产不消费且相等判断忽略的 `AgentDeterministicSummary.features` 表面；通过可观察 metric/tag 结果验证最多 40 棒的既有算法行为。
- [ ] 失败状态保留类型化错误类别与可恢复性：瞬时网络/允许重试的解码或契约耗尽错误提供边界重试；认证/配置类错误提供设置修复；不可恢复错误显示具体原因与下一步；取消不显示为用户错误。
- [ ] 不得再把未知认证、网络、解码或模型契约错误统一折叠为无信息的“失败”，也不得为所有非配置失败无条件显示重试。
- [ ] 将 `FinanceAgentDeterministicSummaryTests.swift` 以最小 `project.pbxproj` diff 正式加入 `FinanceTests` target；票级结果必须实际列出并通过其全部测试，0-test / unknown 结果不得算 PASS。
- [ ] 补充或更新测试，覆盖九项映射、不可用值、40 棒可观察结果、类型化 tag 来源与颜色、本地化英文 chrome、accessibility Dynamic Type 布局，以及网络可重试/认证去设置/不可恢复说明三类失败展示。
- [ ] 修正票 07 的验收溯源：勾选经证据确认的清单，使用分支实际提交 `0b0ccebf914aa72c316ca7ce3d74feb52d16a7b6`，删除或解释 amend 前 `2c5d9c` 的失效引用，并明确旧 294 测试只证明当时的脏工作区。
- [ ] 不修改 `Finance/Agent/Core` 算法、安全闸门、`Finance/DataSources`、`Finance/Services` 或 Repository/Provider 路由。
- [ ] 实现完成后由全新只读 agent 独立复审 Standards 与 Spec，必须达到 0 个 P1/P2/P3；定向测试通过后才允许最终验收。
- [ ] 最终默认离线 Finance 全量测试必须在由本票最终提交创建的独立干净 worktree 中运行，记录总数、通过、跳过、失败、预期失败、设备和 xcresult；不得运行 `FinanceLiveTests` 或 Live Provider。
- [ ] 只有干净提交态的定向验收与最终全量测试均通过，才将本票标记 `resolved`、补充 `## Answer` 和 map 指针；不 push、不创建 PR。

## Comments

- 2026-08-15 两轴复审固定点为 `b590030...e0a7cf0`。Standards：2 个 P2 hard、1 个 P3 judgement；Spec：1 个 P1、4 个 P2、1 个 P3。最终结果包 `/tmp/finance-refresh-final-offline-20260815.xcresult` 的 294/291/3/0 数字真实，但票 04 单元结果包实际为 0 tests，且最终运行使用了未提交的 `project.pbxproj` 重写。
- 用户 `Finance/Resources/Localizable.xcstrings` 当前仍未暂存，复审时 SHA-256 为 `6098283a1390cce4eafdc92487c8f026084434d5b80a9d532677de1382911ca6`。本票允许为缺失翻译提交最小 hunk，因此完成后的整文件 SHA 可以变化，但用户原有未提交 hunk 必须逐项保留。

