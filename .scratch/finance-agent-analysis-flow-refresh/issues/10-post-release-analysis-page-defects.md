# 10 — 发布后分析页缺陷修复

**What to build:** 修复用户在真机/模拟器上报的四个分析目的页缺陷：底部残留系统 tab bar、结果区直接倾倒 stage-2 原始 JSON、阶段一诊断缺少重点与涨跌配色、以及无信息的「程序改写」行。

**Blocked by:** 09 — 最终复审修复与干净提交态发布门禁.

**Blocks:** 无。

**Status:** resolved

- [x] 分析目的页底部不得残留任何未被自绘 chrome 覆盖的系统 tab bar；追问输入区必须占满底部安全区。
- [x] 修复不得改变根页（首页/自选/市场/模拟盘/设置）的底部布局与命中测试；系统 tab bar 在保留自绘栏的页面上仍是底部安全区与触摸拦截的来源。
- [x] 阶段二结果不得以模型原始 JSON 文本出现在对话流中；改为类型化投影 + 规整表单（方向、下单方式、计划价位、信心与理由、风险评估、关键因素、关注点）。
- [x] 计划价位只能来自程序封存的 `ReferenceTradingPlan`，被安全闸门否决的决策不得出现价位。
- [x] 流式阶段不得展示半截 JSON；只显示进度文案。
- [x] 阶段一诊断作为头条结论重点展示，方向经用户既有涨跌约定着色（多头走 gain 色，默认红；空头走 loss 色，默认绿），中性/未知保持 flat 不伪装方向。
- [x] 删除只会渲染成空洞「程序规则改写」的 trace 覆盖行；带 before/after 的字段级改写保持不变。
- [x] 所有新增 chrome 文案补齐英文目录；用户未提交的 `Localizable.xcstrings` 改动不得夹带提交。
- [x] 补充回归：系统 tab bar 缺席、追问栏触底、结果投影与文案不含 JSON、方向配色路由、trace 覆盖不进产品文案。
- [x] 干净 worktree 全量离线测试通过后收口。

## Comments

- 2026-08-16 用户提供 iPhone Air 截图两张：底部输入框下方多出一条白色圆角胶囊；结果区显示 `{"next_bar_prediction":{"reasoning":...}}` 原始 JSON；「程序改写」下两行都是「程序规则改写 / 程序规则改写」。

## Answer

Resolved 2026-08-17。提交 `b9bac3b`（四项缺陷）+ `b858fdd`（壳层修正）。

### 1. 底部残留的系统 tab bar

复现与定位用一次性只读 UI 诊断完成：在真实壳层进入分析页后 dump 层级，发现窗口级存在
`TabBar {{0,829},{420,83}}`（5 个无 identifier 的按钮），而自绘 `tab.*` 已正确消失；
追问栏 frame 为 `(0,765,420,147)`，比独立壳层路径多出 49pt。

根因：`.toolbar(.hidden, for: .tabBar)` 原本加在 `TabView` 自身上。该修饰符作用于**外层**
tab bar，对自己的 bar 无效，因此 iOS 26 的浮动系统 tab bar 一直在绘制，平时被不透明的
`AppTabBar` 完全盖住；分析页移除自绘栏后它就单独露了出来。

第一版修复把该修饰符移进每个 tab —— 胶囊消失、追问栏恢复 98pt，但打破了两条既有 UI 旅程
（`testNewsRedesignSwitchesChannelsClearsOldRowsAndLoadsMore`、
`testSettingsKeepsDiagnosticsReachableAndClearsVisibleCacheOccupancy`）。用同一诊断对比
基线提交 `2c298b3` 测得 `settings.list` frame 完全一致（`0,133.67,402,740.33`），排除布局变化，
确认真正原因是：系统 tab bar 同时承担根页的**底部安全区**与**触摸拦截**——自绘栏覆盖的那条
带内，内容本来就是靠系统 bar 挡住才 `not hittable` 的。全局隐藏它会让带内内容重新可点。

最终修复把该修饰符折进 `hidesAppTabBar()` 修饰符本身：只有移除自绘栏的目的页才隐藏系统栏，
根页布局与命中测试逐像素不变。修复后分析页 `app.tabBars.count == 0`，追问栏
`maxY == window.maxY`。

### 2. 结果 JSON → 规整表单

`AgentOutcomeProjection.analysisResult(from:)` 新增类型化投影 `AgentAnalysisResultModel`；
`AgentAnalysisResultCard` 渲染为表单：方向徽标、下单方式、计划价位表、信心（含模型理由）、
理由、风险评估、关键因素、关注点。

- 计划半边（方向/类型/四个价位）取自程序封存的 `ReferenceTradingPlan`，不读原始模型 JSON，
  因此被安全闸门否决的决策在类型层面就产不出价位。
- 叙述半边（reasoning / risk_assessment / key_factors / watch_points / 两个 confidence
  及其 reasoning）为模型原文，遵循既有中文契约；空白项被丢弃而不是渲染成空 chip。
- 价格经 `Format.price(_:market:)`；信心经 `Format.ratio(_:decimals:0)`——模型只给两位有效
  数字，两位小数会伪造精度。
- 流式阶段改为「正在生成分析结论」进度行；`streamText` 状态整体删除，stage-2 token 只作为
  liveness 信号。

### 3. 阶段一诊断重点化与涨跌配色

诊断块从三行等权文本改为带边框卡片：大号方向结论在顶部，周期/阶段降为次级 label-value 行。
方向色经 `UpDownColor.for_(_:)` 路由用户既有的涨跌约定——多头取 gain 角色（默认红）、
空头取 loss 角色（默认绿），与行情页颜色语义一致；中性与未知保持 flat，不伪造方向。
卡片描边同色 45% 透明度。

### 4. 「程序改写」

两条无信息行来自 trace 文件的 `program_overrides`：它们只带一个内部规则 kind，没有
before/after，因此只能渲染成「程序规则改写 / 程序规则改写」。这些行不再投影到卡片（仍保留在
审计 trace 文件中），随之删除已不可达的 `.traceOverride` 字段、`.traceRule` 恢复原因和
`AgentProgramRewriteSemantic`。带 before/after 的字段级改写行为不变。

### 回归

新增/改写测试：

- `FinanceLaunchUITests.testAnalysisDestinationHidesCustomTabBarOnConfirmAndConversation`
  增加 `app.tabBars.count == 0` 与追问栏触底断言。原测试只断言自绘 `tab.*` 标识符，
  正是这个盲区让系统栏缺陷漏了出去。
- `testStage2ResultProjectsSealedPlanAndNarrativeInsteadOfRawJSON`
- `testStage2ResultCardCopyNeverContainsRawJSONPunctuation`
- `testStage2ResultIsAbsentWithoutASealedRun`
- `testStage2ResultKeepsNarrativeWhenNoPlanSurvivedTheSafetyGate`
- `testPlanAndDiagnosisDirectionsUseTheConfiguredGainLossRouting`（两种约定下都断言
  多头/bullish 同色、多空异色）
- `testTraceProgramOverridesNeverReachTheRewriteList`（取代旧的
  `testTraceOverrideDetailProjectsToClosedSemanticAndNeverProductCopy`）
- `testFieldLevelRewritesStillProjectWithBeforeAndAfter`
- `FinalAcceptanceTests` 的源码门禁改为断言流式无障碍文案在追问栏、且
  `AgentConversationView` 不含 `Text(verbatim: streamText)`。

本地化：新增 14 个英文目录条目。用户未提交的 `Localizable.xcstrings` Xcode 重排保持未暂存，
提交进索引的 blob 由 `git hash-object` 从 `HEAD` 单独构造，只含新增 key 的精确 hunk。

### 验收

见下方 Comments 中的最终全量记录。

- 2026-08-17 干净 worktree（`git worktree add --detach` @ `b858fdd`）默认离线 `Finance` 全量：
  **348 total / 345 passed / 3 skipped / 0 failed / 0 expected failures**，退出码 0，
  `result: Passed`，约 23.6 分钟，iPhone 17 Pro / iOS 26.5（build 23F77）/ arm64，
  UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`。三条跳过仍是文档记载的条件跳过
  （Release 冷启动专项、iPad 专项、opt-in 公网 tracer）。未运行 `FinanceLiveTests`。
  同一 worktree 9 个 `validate_*.sh` 与 Core 对账全部 PASS，零项目编译 warning。
  因本票改动了应用壳层，补跑 iPad 专项：iPad Pro 13-inch (M5) / iOS 26.5 上 1/1 通过。
