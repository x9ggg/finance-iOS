# 02 — K 线非阻断诊断与 20 根边界

**What to build:** 用户拿到可解析的已收盘 K 线后立即看到可用的本地分析。连续性缺口、不足 120 根、陈旧和未知日历不再直接产出数据质量 No-Plan；20 根及以上继续阶段一，1–19 根显示部分本地结果并正常跳过模型，空数据或没有任何可用 K 线才明确失败。

**Blocked by:** 01 — 新会话运行状态与结果缓存退场.

**Status:** resolved

- [x] K 线仍只经 Repository 读取，目标仍为 120 根已收盘日 K，正在形成的头棒不进入 AnalysisSnapshot。
- [x] Bridge 在计算可用根数前完成既有时间身份、顺序、重复、收盘状态和 OHLC 净化处理。
- [x] 含 `continuity_gap` 且至少有 20 根可用 K 线的序列保留机器码与解释，同时继续构造模型客户端并进入阶段一。
- [x] 少于 120 根但至少有 20 根可用 K 线的序列显示实际根数和非阻断诊断，同时继续阶段一。
- [x] 陈旧行情和未知日历的新鲜度不确定性保持可见，但不再成为模型前硬短路。
- [x] 1–19 根可用 K 线能产出可计算的价格与区间事实，本地步骤标为“部分完成”，阶段一和阶段二均标为“已跳过”，模型调用数为零。
- [x] 空响应、解码失败或净化后无可用 K 线时显示技术失败，模型客户端不被构造或调用。
- [ ] 非阻断诊断以低强调度黄色提示呈现，包含问题含义、实际 K 线根数以及“已基于现有数据继续分析”的说明。
- [x] 数据质量问题不再生成数据质量 No-Plan 卡；阶段一闸门和阶段二安全闸门仍是正常 No-Plan 来源。
- [x] 阶段一 wait/unknown 仍只调用一次模型并跳过阶段二；阶段二安全闸门行为保持不变。
- [x] 既有数据质量契约改为分别断言“问题码被识别”和“该问题是否阻断”，不删除问题码可观察性。
- [x] 增加 20 根以上连续性缺口、20–119 根、1–19 根和零可用根数的 Bridge 级定向测试。
- [x] 不修改 Provider 路由、Repository 缓存策略或 Core 算法。

## Comments

- 2026-08-14 暂行实现记录（未独立验收，不是 Answer）：
  - 实现提交：`bb2f83bbd7d7dc6b83871a2ef5f2e0163119f08f`
  - `/implement --effort 3`：运行时无 `spawn_subagent`，本会话按 implementer / reviewer / tests / plan-alignment persona 与 artifact 走完 2 轮，复审 0 open。
  - `/code-review` 固定点 `316771d1419dc0d7f10e11298012c4102d963e16`：Standards 0 hard / Spec 0 missing。黄色 3×3 提示留给票 03/04；本票只在 Bridge/runner 接缝发布 `AgentKlineQualityDiagnostics`。
  - 改动要点：
    - `RepositoryKlineQualityPipeline` 在不改 Core 的前提下重映射非阻断 `.ineligible`
    - ≥20 根进入既有 preflight + 阶段一；1–19 本地“部分完成”、两阶段 skipped、`makeClient=0`
    - 空/0 可用/乱序/重复 → `.failed(.noUsableBars)`，不是数据质量 No-Plan
  - 定向测试（iPhone Air，iOS 26.5，UDID `C3415024-7575-481B-93EB-D1723775456F`）：

    ```
    xcodebuild -project Finance.xcodeproj -scheme Finance \
      -destination 'platform=iOS Simulator,id=C3415024-7575-481B-93EB-D1723775456F' \
      -only-testing:FinanceTests/FinanceAgentKlineQualityContractTests \
      -only-testing:FinanceTests/FinanceAgentOrchestrationContractTests \
      -only-testing:FinanceTests/FinanceAgentKlineRoutingContractTests \
      -resultBundlePath /tmp/finance-refresh-ticket02-impl.xcresult \
      test
    ```

    结果包：`/tmp/finance-refresh-ticket02-impl.xcresult`  
    总计 60 / 通过 60 / 失败 0 / 跳过 0 / 预期失败 0，`result=Passed`
  - 未改 `Finance/Agent/Core`、`Finance/DataSources`、`Finance/Services`；`objectVersion` 仍为 55；未碰用户 `Localizable.xcstrings`。
  - 未标 resolved，未写正式 Answer。
- 2026-08-14 独立验收（`ticket_02_verify`，未改生产代码，不采信实现方自述，未复用 `/tmp/finance-refresh-ticket02-impl.xcresult`）：
  - HEAD `44acc9427a6fa18ed9746b54857a98a79826404c`；实现 `bb2f83bbd7d7dc6b83871a2ef5f2e0163119f08f` 是其祖先。
  - 设备：iPhone Air，iOS 26.5（osBuild 23F77），UDID `C3415024-7575-481B-93EB-D1723775456F`。
  - 定向：`FinanceAgentKlineQualityContractTests` + `FinanceAgentOrchestrationContractTests` + `FinanceAgentKlineRoutingContractTests`。
  - 结果包 `/tmp/finance-refresh-ticket02-verify.xcresult`：**总计 60 / 通过 60 / 失败 0 / 跳过 0 / 预期失败 0**，`result=Passed`。
  - 覆盖问题码可观察性、非阻断路由、20 根边界、阶段调用次数。
  - `git diff 316771d bb2f83b -- Finance/Agent/Core Finance/DataSources Finance/Services` 为空。
  - 用户 `Localizable.xcstrings` SHA-256 仍为 `324b05da03385ad655956b9c6abfa666214fee4f85e93c1eddeb06ea19fa808a`。
  - 黄色 3×3 提示 UI 按票面留空给 03/04；Bridge 已发布诊断 payload。
  - 判定：**PASS**。

## Answer

Bridge 在不改 Core `DataQualityGate` 的前提下重映射非阻断质量问题。`continuity_gap`、不足 120、陈旧、未知日历在有可用已收盘棒时不再产出数据质量 No-Plan；≥20 根进入阶段一，1–19 根本地“部分完成”并跳过模型，0 根/空/解码失败为技术失败。问题码与继续分析说明由 `AgentKlineQualityDiagnostics` 发布。

实现 SHA：`bb2f83bbd7d7dc6b83871a2ef5f2e0163119f08f`  
独立定向验收：PASS（`/tmp/finance-refresh-ticket02-verify.xcresult`，60/60）

Map context: [map.md#ticket-02](../map.md#ticket-02)

