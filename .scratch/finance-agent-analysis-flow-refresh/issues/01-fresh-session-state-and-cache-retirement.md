# 01 — 新会话运行状态与结果缓存退场

**What to build:** 用户每次进入 Finance Agent 分析目的页时都得到一次真正的新分析，而不是看见上次结论被瞬间恢复。重新进入要清空旧管线、结论、消息和推荐问题，并重新执行本地计算与符合条件的模型阶段；同一页面内的追问仍冻结使用本次 AnalysisSnapshot，Repository 的短时行情缓存也继续生效。

**Blocked by:** None — can start immediately.

**Status:** resolved

- [x] 首次进入符合条件的股票时，分析正常运行并得到现有阶段结论或参考计划。
- [x] 离开后重新进入相同股票、交易日、模型和决策档位时，不恢复旧结论、旧流式文本、旧消息或已消耗的推荐问题。
- [x] 两次独立进入都会重新执行本地计算并重新调用所有符合条件的模型阶段；旧分析结果缓存不得让第二次运行提前返回。
- [x] “新分析”不绕过 Repository，也不强制绕过其短时行情缓存。
- [x] 同一页面访问中的所有追问继续冻结到本次 AnalysisSnapshot，不刷新行情、不切换 bars fingerprint。
- [x] 会话消息仍只存在于当前页面生命周期，离开后不落盘。
- [x] 分析留痕、脱敏和用户清理缓存的既有行为保持不变。
- [x] 离开页面仍会取消正在进行的基础分析和追问，旧任务不能在新页面写回状态。
- [x] 分析运行状态能在既有管线接缝表达五个语义步骤及等待、进行中、完成、已跳过、失败五种状态，供后续页面使用。
- [x] 定向契约测试证明连续两次独立运行都会执行模型，而单页追问仍使用冻结快照。
- [x] Core 黄金对拍、程序权威、阶段一闸门和阶段二安全闸门均不改变。

## Comments

- 2026-08-14 暂行实现记录（未独立验收，不是 Answer）：
  - 实现提交：`e4df1b65180e5f0b71947312bd1d8b3347396933`
  - 改动文件：
    - `Finance/Agent/Bridge/AgentAnalysisResultCache.swift` — `AgentCachedAnalysisRunner` 不再 lookup/store；删除 `.hit`
    - `Finance/Agent/Bridge/AgentAnalysisRunState.swift` — 五步×五态、本地配置就绪、`AgentAnalysisRunSession` generation
    - `Finance/Agent/Views/AgentConversationView.swift` — 新访问 beginVisit；去掉 cache-hit 恢复；离页 invalidate
    - `FinanceTests/FinanceAgentFollowUpCacheTests.swift` — 新合同 + 保留追问冻结/留痕清理
  - 跨入口缓存退场：runner 不再 `lookup`/`store`。`AgentAnalysisResultCache` actor 仍保留，`AgentCacheMaintenance.clearUserCaches()` / `removeAll()` 不崩。
  - 五步状态模型：`AgentAnalysisPipelineStep` + `AgentAnalysisPipelineStepState`，由 runner 发布，供票 03 订阅。本票未做沉浸式五步 UI。
  - 定向测试（iPhone Air，iOS 26.5，UDID `C3415024-7575-481B-93EB-D1723775456F`）：

    ```
    xcodebuild -project Finance.xcodeproj -scheme Finance \
      -destination 'platform=iOS Simulator,id=C3415024-7575-481B-93EB-D1723775456F' \
      -only-testing:FinanceTests/FinanceAgentFollowUpCacheTests \
      -resultBundlePath /tmp/finance-refresh-ticket01-impl-green.xcresult \
      test
    ```

    结果包：`/tmp/finance-refresh-ticket01-impl-green.xcresult`  
    总计 14 / 通过 14 / 失败 0 / 跳过 0 / 预期失败 0，`result=Passed`
  - 未改 `Finance/Agent/Core`、`Finance/DataSources`、`Finance/Services`；未改 `project.pbxproj`（`objectVersion` 仍为 55）；未碰用户 `Localizable.xcstrings`。
  - 未标 resolved，未写正式 Answer。
- 2026-08-14 独立验收（`ticket_01_verify`，未改生产代码，不采信实现方自述数字，未复用 `/tmp/finance-refresh-ticket01-impl-green.xcresult`）：
  - HEAD `32c43eaea077d9f913f055441ae370c6de7b0615`（claimed）；实现 `e4df1b65180e5f0b71947312bd1d8b3347396933` 是其祖先。
  - 设备：iPhone Air，iOS 26.5（osBuild 23F77），UDID `C3415024-7575-481B-93EB-D1723775456F`。
  - 定向：`FinanceTests/FinanceAgentFollowUpCacheTests`，结果包 `/tmp/finance-refresh-ticket01-verify.xcresult`。
  - `xcrun xcresulttool get test-results summary`：**总计 14 / 通过 14 / 失败 0 / 跳过 0 / 预期失败 0**，`result=Passed`。
  - 覆盖新会话、结果缓存退场、冻结快照、离页取消、五步×五态发布。
  - `git diff 25d61c2 e4df1b6 -- Finance/Agent/Core Finance/DataSources Finance/Services` 为空。
  - 用户 `Localizable.xcstrings` SHA-256 仍为 `324b05da03385ad655956b9c6abfa666214fee4f85e93c1eddeb06ea19fa808a`。
  - 判定：**PASS**。

## Answer

跨入口分析结果缓存已退役。每次进入 `AgentAnalysisFlow` 都 `beginVisit()` 清空 session 并重新跑本地计算与符合条件的模型阶段；同页追问仍冻结本次 `AnalysisSnapshot`；离页 cancel + invalidate 阻止旧 generation 写回。五步×五态进度由 Bridge runner 发布，供票 03 使用。

实现 SHA：`e4df1b65180e5f0b71947312bd1d8b3347396933`  
独立定向验收：PASS（`/tmp/finance-refresh-ticket01-verify.xcresult`，14/14）

Map context: [map.md#ticket-01](../map.md#ticket-01)
