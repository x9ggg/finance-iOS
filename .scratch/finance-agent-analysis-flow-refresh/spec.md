# Finance Agent：沉浸式分析对话与非阻断 K 线质量诊断

Status: ready-for-agent

本规格是对既有 Finance Agent 分析流的后续产品裁决。它覆盖原规格中“数据质量问题一律在模型前短路”和“重复进入复用分析结果”两项行为，但不改变阶段一闸门、阶段二安全闸门、程序权威、参考计划、隐私确认或 Repository 边界。

## Problem Statement

用户进入 Finance Agent 后，当前页面与已确认的设计方向明显不一致：底部仍保留全局 Tab Bar，分析进度只是三行弱提示，缺少可读的本地指标摘要，底部输入区和推荐问题也不像一段真正的对话。用户已经发送的追问以左对齐裸文本出现，无法快速区分自己和 AI 的发言。

更严重的是，应用虽然已经从 Repository 取得并解析了 K 线，却会因为 `continuity_gap`、不足精确 120 根、行情陈旧或日历无法确认新鲜度等数据质量问题，在任何模型调用前直接产出数据质量 No-Plan。截图中的连续性缺口很可能来自春节交易日历覆盖不完整，而不是 Provider 没有返回数据；用户因此看到“没有参考计划”，却看不到已经取得的数据、可计算的指标或后续研判。

重复进入同一股票时，当前页面还会恢复上一次分析结果。用户已经明确选择“每次进入都是新的分析”，因此旧结论、旧对话和旧推荐问题不应再次出现，也不应伪装成一次新的运行。

## Solution

把 Finance Agent 的分析目的页重构为沉浸式、动态数据驱动的分析对话：隐藏该目的页上的全局 Tab Bar，保留返回按钮与系统侧滑返回；用五步管线卡片、3×3 本地指标摘要、几何特征标签和固定底部输入区呈现真实进度；分析完成后在同一滚动内容中追加阶段结论、参考计划、推荐追问和聊天记录。

K 线仍只经 Repository 获取，目标仍为 120 根已收盘日 K，但 Bridge 不再把连续性、数量不足 120、陈旧或日历不确定等质量问题当作模型前的硬短路。只要存在可解析的已收盘 K 线，就立即完成可用的本地解析并展示诊断；达到 20 根时继续阶段一，未达到 20 根时明确显示样本不足并正常跳过两个模型阶段。空数据、没有任何可解析 K 线、网络失败、解码失败或缺少必要模型配置仍是失败。

阶段一闸门和阶段二安全闸门保持不变。阶段一为等待或未知时，阶段二正常跳过；阶段二安全闸门仍可把不安全产物减成 No-Plan。每次新进入分析目的页都清空旧页面状态并重新运行本地计算与模型分析；Repository 的短时行情缓存继续有效，同一页面内的追问继续冻结使用本次分析快照。

所有真正发送的用户文本——自由输入和已点击的推荐追问——统一显示为右对齐蓝色气泡；AI 回复保持左对齐并流式出现。股票选择本身不伪造为用户消息。

## User Stories

### 导航与页面框架

1. As a Finance Agent user, I want the analysis destination to fill the screen without the global Tab Bar, so that the page matches the focused analysis experience I selected.
2. As a Finance Agent user, I want the one-time outbound-data confirmation to use the same full-screen destination, so that the Tab Bar does not appear briefly before analysis starts.
3. As a user entering from stock detail, I want Back to return to that stock detail, so that navigation preserves my entry path.
4. As a user entering from code input, I want Back to return to code input, so that navigation preserves my entry path.
5. As a user, I want the system edge-swipe gesture to keep working, so that the redesign does not replace standard iOS navigation behavior.
6. As a user, I want the code-input page and stock-detail page to keep their existing Tab Bar behavior, so that only the analysis destination becomes immersive.
7. As a user, I want the header to show the actual stock name, so that I always know which security is being analysed.
8. As a user, I want the header subtitle to show the actual market, code and configured model, so that the page never hard-codes a design-sample security or model.
9. As a user, I want the bottom composer to respect the keyboard and device safe area, so that I can type without covering content or the Home indicator.

### 分析管线

10. As a user, I want a bordered analysis-pipeline card, so that progress reads as one coherent process rather than three unrelated dots.
11. As a user, I want the pipeline card to show the configured model dynamically, so that the visible model matches the request that will actually run.
12. As a user, I want the first step to report model-service configuration readiness, so that a missing endpoint or key fails before model work begins.
13. As a user, I want configuration readiness checked locally without an extra network request, so that opening the page does not add avoidable latency or quota use.
14. As a user, I want the second step to report how many daily candles were read, so that I can see the actual sample size.
15. As a user, I want the third step to report local feature computation, so that I can distinguish deterministic work from model work.
16. As a user, I want the fourth step to represent 阶段一, so that the diagnostic model call has a visible place in the flow.
17. As a user, I want the fifth step to represent 阶段二, so that reference-plan generation has a visible place in the flow.
18. As a user, I want every pipeline step to have one of waiting, in-progress, completed, skipped or failed states, so that a skipped safety branch is not mistaken for a crash.
19. As a user, I want completed steps, active steps, pending steps and failed steps to use distinct design-consistent colours, so that state is understandable at a glance.
20. As a user, I want the trailing status text to explain details such as candle count, partial completion or “建议观望”, so that a dot colour is never the only explanation.
21. As a user, I want state transitions to follow actual pipeline events, so that the page never plays a fake progress animation.

### K 线读取、解析与质量诊断

22. As a user, I want the app to continue requesting a target window of 120 closed daily candles, so that normal analyses retain the intended amount of context.
23. As a user, I want the app to parse however many usable closed candles it actually receives, so that an incomplete response is still useful.
24. As a user, I want an in-progress candle excluded from model analysis, so that the snapshot does not change while the model reasons over it.
25. As a user, I want canonical ordering, duplicate handling and field normalisation completed before usable candles are counted, so that local metrics read one stable series.
26. As a user, I want a continuity gap to appear as a warning rather than a model-blocking No-Plan, so that holiday or suspension gaps do not erase the rest of the analysis.
27. As a user, I want fewer than 120 candles to appear as a warning rather than a model-blocking No-Plan, so that the app can use the data that exists.
28. As a user, I want stale-data and unknown-calendar findings to remain visible as warnings, so that removing the hard block does not hide uncertainty.
29. As a user, I want warnings to state that analysis continued from the available candle count, so that I understand the reduced evidence base.
30. As a user, I want one to nineteen usable candles parsed and displayed locally, so that the page does not discard valid data.
31. As a user, I want one to nineteen usable candles to skip 阶段一 and 阶段二 normally, so that the model is not asked to reason without its EMA20/ATR14 preconditions.
32. As a user, I want the local-feature step to say “部分完成” when fewer than twenty candles are available, so that limited output is not styled as a technical failure.
33. As a user, I want twenty or more usable candles to enter 阶段一 despite gaps, staleness or a window shorter than 120, so that data-quality diagnostics no longer act as a hard gate.
34. As a user, I want an empty response to fail clearly, so that the page does not pretend an analysis occurred.
35. As a user, I want a payload with no usable candle after parsing and normalisation to fail clearly, so that malformed values are not sent to the model.
36. As a user, I want network and decoding errors distinguished from non-blocking quality warnings, so that I know whether retrying can help.
37. As a user, I want all market data to continue coming through the Repository, so that the Agent does not invent a second Provider path.
38. As a user, I want the Repository's short-lived market-data cache retained, so that re-entering within a few minutes does not force a redundant public-data request.

### 本地指标与分析依据

39. As a user, I want a 3×3 numeric summary to appear after local computation, so that the important deterministic facts are visible before the model finishes.
40. As a user, I want the newest closed price shown as 现价, so that the summary has a clear price anchor.
41. As a user, I want the aligned EMA20 and ATR14 shown, so that the summary reflects the current algorithm rather than an obsolete design sample.
42. As a user, I want the high and low of the most recent available forty-bar window shown, so that I can see the local range.
43. As a user, I want the current close's position inside that range shown, so that I can tell whether price is near the upper, middle or lower area.
44. As a user, I want range width divided by ATR shown, so that raw range size is normalised by volatility.
45. As a user, I want distance to the upper and lower range boundaries shown in ATR units, so that nearby structure is comparable across securities.
46. As a user, I want unavailable metrics rendered as unavailable rather than as zero, so that missing warm-up data is not mistaken for a real value.
47. As a user, I want feature tags for zone, swing structure, H/L count, barbwire candidacy and recent breakout events, so that the main structural signals are scannable.
48. As a user, I want feature-tag colours to follow the app's gain/loss convention and neutral states, so that colour meaning stays consistent across the product.
49. As a user, I want the existing detailed 分析依据 to remain available below the summary, so that the visual redesign does not remove auditable evidence.

### 阶段结果、No-Plan 与错误恢复

50. As a user, I want a 阶段一 wait or unknown result displayed as a completed diagnosis with “建议观望”, so that a safety conclusion is not presented as a failure.
51. As a user, I want 阶段二 marked as skipped when the 阶段一闸门 says wait or unknown, so that the UI reflects the actual call sequence.
52. As a user, I want the 阶段一 diagnosis retained when 阶段二 is skipped, so that useful analysis is not discarded.
53. As a user, I want the 阶段二安全闸门 to continue producing a labelled No-Plan, so that unsafe or incomplete reference plans remain blocked.
54. As a user, I want No-Plan to retain its machine code and Chinese explanation, so that normal safety output remains auditable.
55. As a user, I want the full pipeline card, numeric summary and feature tags to remain visible after completion, so that the result keeps its context.
56. As a user, I want the diagnosis, reference plan or No-Plan appended below the deterministic summary, so that results read in execution order.
57. As a user, I want model content streamed on the left, so that I can begin reading without waiting for the entire response.
58. As a user, I want a failed pipeline row to turn red and show a concise explanation, so that technical failure is visually distinct from a skipped safety branch.
59. As a user, I want a retry action next to a recoverable failure, so that I can resume without leaving the page.
60. As a user, I want retry to restart at the failed boundary while preserving valid earlier results, so that an 阶段二 failure does not refetch candles or recompute everything.
61. As a user, I want fetched candles and local metrics retained after a model failure, so that the page does not become blank while I decide to retry.
62. As a user missing model configuration, I want a direct route to Settings, so that the failure message leads to the required fix.
63. As a user leaving the page, I want any in-flight analysis or follow-up cancelled, so that navigation stops further token use.

### 追问与消息呈现

64. As a user, I want the composer visible from the start of analysis, so that the page layout does not jump when the result arrives.
65. As a user, I want the composer disabled until a base diagnosis or No-Plan can support follow-up, so that a question is never sent without an analysis snapshot.
66. As a user, I want the composer disabled while the AI is streaming a reply, so that follow-ups remain serial and deterministic.
67. As a user sending free text, I want my message to appear immediately in a right-aligned blue bubble, so that the conversation clearly shows what I asked.
68. As a user tapping a suggested follow-up, I want that text converted into the same right-aligned user bubble, so that suggested and typed questions follow one message rule.
69. As a user, I want stock selection to remain page context rather than a fabricated user bubble, so that the transcript contains only things I actually sent.
70. As a user, I want AI replies left-aligned and streamed beneath my question, so that speaker roles are visually unambiguous.
71. As a user, I want unanswered suggested questions to remain available after each reply, so that I can explore more than one suggested direction.
72. As a user, I want a sent suggestion removed from the remaining buttons, so that I am not prompted to ask the exact same question twice.
73. As a user, I want all follow-ups in one page visit anchored to the same AnalysisSnapshot, so that figures do not change in the middle of a conversation.
74. As a user asking for peer comparison, I want the existing “未纳入板块横截面数据” limitation preserved, so that the redesign does not imply unavailable evidence.
75. As a user receiving a 阶段一 or 阶段二 No-Plan, I want follow-up controls enabled, so that I can ask why the safety branch was taken.

### 新会话、隐私与可访问性

76. As a user entering the analysis destination again, I want a new analysis run rather than a restored conclusion, so that every visit starts from current session intent.
77. As a user entering again, I want old messages and consumed suggestion state cleared, so that a previous transcript is never presented as the new session.
78. As a user entering again, I want local features and both eligible model stages run again even when the Repository returns cached market data, so that the page does not disguise a restored result as new work.
79. As a user, I want the one-time outbound-data consent to remain persisted, so that “new analysis” does not mean repeated privacy prompts.
80. As a VoiceOver user, I want stable labels and identifiers on pipeline rows, metrics, warnings, bubbles, suggestions, retry and composer controls, so that the new experience is operable without sight.
81. As a Dynamic Type user, I want cards, metrics and bubbles to wrap without page-wide horizontal scrolling, so that larger text remains readable.
82. As a user of either supported app language, I want interface chrome localised while model-produced analysis remains within its existing Chinese-only contract, so that the redesign follows repository localisation rules without changing model semantics.
83. As a user, I want the approved dark, hairline, rounded-card and blue-accent visual language applied consistently, so that the implementation is recognisably the approved design rather than a loose reinterpretation.

## Implementation Decisions

### Scope and precedence

- This work modifies the Finance Agent presentation and Bridge orchestration plus the application shell's visibility decision for the Agent destination. It does not create a new market-data path.
- The imported Core remains unchanged apart from previously allowed mechanical renames. Its EMA20/ATR14 computation, 逐棒几何, 程序权威, 阶段一闸门 and 阶段二安全闸门 remain authoritative.
- This spec intentionally supersedes the original Finance Agent requirement that every data-quality issue produce a pre-model No-Plan. It also supersedes cross-entry analysis-result reuse.
- The existing one-time outbound-data confirmation, authorized streaming transport, keychain rules, HTTPS requirement, reference-plan disclaimer and non-persistence of conversation messages remain unchanged.

### Navigation and shell

- The custom global Tab Bar is hidden only while `AgentAnalysisFlow` is the active destination, including its outbound-confirmation state and conversation state.
- Code input, stock detail and all unrelated pushed screens retain existing Tab Bar behaviour.
- Existing navigation destinations and entry-dependent Back behaviour remain intact. The implementation must preserve the system edge-swipe gesture rather than replacing navigation with a modal-only flow.
- The header uses dynamic stock name, market-qualified code and active model. Design-sample values are never literals in production presentation.

### Five-step presentation state

- The pipeline has exactly five semantic rows: model-service configuration, daily K-line read, local feature computation, 阶段一, and 阶段二.
- Each row has a state from the closed set `waiting`, `inProgress`, `completed`, `skipped`, `failed`, plus dynamic detail text. “部分完成” is detail on a completed local-computation row, not a sixth failure-like state.
- Configuration readiness validates local endpoint/model/key availability only. It must not issue a separate test request on page entry; the first real model call is the network/authentication proof.
- The UI subscribes to actual orchestration events. Cached Repository data may complete the K-line row quickly, but the page must not manufacture delays or animate fake work.
- A 阶段一 wait/unknown outcome maps to completed with “建议观望”; 阶段二 maps to skipped. A 阶段二 safety veto maps to completed analysis plus a No-Plan, not to a transport failure.

### K-line normalisation and non-blocking quality diagnostics

- Repository remains the only market-data entry. The target remains 120 closed daily candles, while the analysis uses the actual usable closed count.
- Bridge performs existing canonical mapping and sanitation before counting usable bars: time identity normalisation, ordering, duplicate handling, exclusion of the forming head, and safe OHLC normalisation or rejection of an unusable row.
- Data-quality evaluation continues to produce machine-readable issue codes and explanations. For a series with at least one usable closed candle, insufficiency relative to 120, continuity gaps, staleness and unknown-calendar freshness uncertainty become diagnostics rather than `.ineligible` terminal outcomes.
- If no usable closed candle remains, or the response cannot be fetched or decoded, the pipeline fails before a model client is used.
- One to nineteen usable candles produce local price/range facts where possible, unavailable EMA20/ATR14-dependent values render as unavailable, the local-computation row completes with “部分完成”, and both model stages are skipped.
- Twenty or more usable candles enter the existing Core preflight and 阶段一 even when non-blocking quality diagnostics exist. The Bridge must not weaken Core validation or fabricate missing indicator warm-up values.
- Non-blocking findings appear as a low-emphasis amber diagnostic near the numeric summary. The text names the finding and actual candle count and explicitly says analysis continued where applicable.
- Data-quality findings no longer create a data-quality No-Plan card. Empty/unparseable data is a technical failure; 阶段一 and 阶段二 remain the only normal No-Plan sources in this redesigned flow.

### Deterministic summary and feature tags

- The 3×3 summary uses the newest closed candle and the most recent available window capped at 40 bars.
- Row one is 现价, EMA20 and ATR14. Row two is recent-window high, recent-window low and close position within that range. Row three is range width divided by current ATR, distance to the upper boundary in ATR units and distance to the lower boundary in ATR units.
- Close position and ATR-relative values reuse the existing `SimpleMarketFeatures` definitions. No parallel calculation vocabulary is introduced in Views.
- Missing or non-finite values render as unavailable, never as zero. Price and ratio formatting reuse the app's numeric conventions.
- Feature tags reuse current deterministic outputs: zone, swing structure, H/L count candidate, barbwire candidacy and recent breakout/test/failure events.
- The approved UI does not restore the obsolete MA5/MA20/MA60, annualised-volatility or volume-ratio design-sample feature set.
- The existing detailed 分析依据 remains available after the summary and retains contained horizontal scrolling for wide tables.

### Completion, errors and retry

- Pipeline, numeric summary and feature tags remain visible after completion. Diagnosis, reference plan or No-Plan, then suggestions and conversation are appended in the same vertical content flow.
- Transport, authentication, decoding and exhausted contract-retry errors map to a failed pipeline row and a concise error presentation with retry when recovery is possible.
- Retry resumes from the failed boundary using validated earlier artifacts. A failed 阶段二 reuses the fetched snapshot, local features and accepted 阶段一 output; a failed 阶段一 reuses the snapshot and local features; a failed K-line read restarts the read.
- Missing configuration provides a route to Settings. Returning from Settings starts a new eligible attempt rather than pretending the previous row succeeded.
- Leaving the destination cancels the active base-analysis task and active follow-up task, preserving current token-spend behaviour.

### Session, result cache and frozen follow-ups

- Cross-entry analysis-result lookup and restoration are disabled for this experience. Every new `AgentAnalysisFlow` destination instance starts with empty pipeline state, empty result, empty transcript and all suggestions unconsumed.
- Every new entry reruns deterministic computation and all eligible model stages. This is an intentional product choice even though it may incur another model charge.
- Repository's existing short-lived market-data cache remains active. “New analysis” does not mean bypassing Repository or forcing a redundant Provider request.
- Within one page visit, `AgentFollowUpSession` continues to freeze the same AnalysisSnapshot and in-memory history. Follow-ups do not refresh market data or restore a previous visit's transcript.
- Analysis trace records retain their existing cache-directory and redaction behaviour. Removing result restoration does not remove auditable program rewrite traces.

### Messages, suggestions and composer

- Only sent user content is a message. Code selection and automatic analysis start are context, not synthetic transcript entries.
- Free-text sends and suggestion taps share one role-based user-message renderer: trailing alignment, blue rounded bubble, constrained maximum width and natural multi-line wrapping.
- Assistant content remains leading-aligned. Follow-up responses stream into the assistant side beneath the corresponding user bubble.
- Suggested questions remain buttons until tapped. A sent suggestion is removed from the remaining set; unsent suggestions return after streaming completes.
- The composer is always present in the bottom safe area. Before a base diagnosis/No-Plan it is disabled with analysis-specific placeholder copy. During any model stream it remains visible but disabled. After an eligible base result it uses the normal “继续追问…” state.
- The conversation is strictly serial: at most one base-analysis or follow-up request owns the composer at a time.
- A user bubble appears immediately after send, before the assistant stream completes. Failed follow-up delivery keeps the user's sent text visible and exposes retry/error feedback without duplicating the bubble.

### Documentation and compatibility

- The domain glossary and Finance Agent architecture documentation must be updated so “数据质量闸门” no longer falsely describes the production Bridge behaviour after this feature. 阶段一闸门 and 阶段二安全闸门 retain their established meanings.
- The original implementation tickets remain historical evidence. Their exact-120, data-quality No-Plan and cross-entry cache assertions must not be treated as current acceptance criteria after this spec.
- Interface chrome follows existing localisation, Dynamic Type, VoiceOver, touch-target and gain/loss-colour conventions. Model-produced analysis remains Chinese under the existing contract.

## Testing Decisions

Good tests assert externally observable outcomes at the highest available boundary: which pipeline state and result are produced for a given Repository snapshot and model script, what the user can see and operate, and how many model stages are called. Tests must not assert private SwiftUI state, helper-method order or arbitrary animation timing.

No new injection seam is required. Two existing high-level seams are necessary because orchestration safety and visual layout cannot be proved credibly at the same boundary.

### Seam 1: analysis-pipeline contract

Use the existing Bridge-level analysis runner with a controlled Repository outcome, calendar and replay streaming client. This is the primary behavioural seam and should cover:

- A continuity-gap series with at least 20 usable bars emits an amber diagnostic, constructs the client and enters 阶段一.
- A series shorter than 120 but with at least 20 usable bars continues to 阶段一 and reports the actual count.
- Stale or unknown-calendar diagnostics remain visible without becoming a pre-model No-Plan.
- One to nineteen usable bars return partial local output and make zero model calls.
- Empty or wholly unusable data fails and makes zero model calls.
- 阶段一 wait/unknown makes exactly one model call, completes 阶段一, skips 阶段二 and produces the existing stage-one No-Plan presentation.
- A 阶段二 safety veto preserves the existing safety No-Plan contract.
- A retry at 阶段一 or 阶段二 reuses earlier artifacts and does not re-read K lines unnecessarily.
- Two separate analysis-destination runs do not hit the old analysis-result cache and each perform eligible model work.
- One page's follow-ups retain a frozen snapshot and in-memory-only conversation.

Prior art is the existing Finance Agent K-line quality, orchestration and follow-up/cache contract suites. Existing issue-code tests should continue validating diagnostics, while assertions that every issue is `.ineligible` or that a cache hit suppresses a new run must be rewritten to the new product contract.

### Seam 2: fixture-driven UI journey

Use the existing Agent fixture launch path and stable accessibility identifiers. UI journeys should cover:

- The analysis destination and outbound confirmation hide the custom Tab Bar, while Back and edge-swipe return to the correct source screen.
- The dynamic header and five pipeline rows are visible and expose meaningful state labels.
- The 3×3 summary and feature tags render without making the page wider than the device.
- A non-blocking continuity-gap fixture reaches a diagnosis instead of the old data-quality No-Plan.
- A sub-20-bar fixture shows partial local output and skipped model rows without red failure styling.
- The composer is visible but disabled during base analysis, becomes enabled after a diagnosis/No-Plan, and is disabled again during a streamed follow-up.
- Sending free text creates a trailing user bubble; tapping a suggestion creates the same bubble; the assistant response is leading-aligned.
- User-bubble geometry stays near the trailing page edge, remains narrower than the page and wraps long text.
- Consumed suggestions disappear and remaining suggestions return after the stream.
- Leaving and re-entering starts with no old conclusion or transcript and performs a fresh fixture analysis.
- Error presentation exposes retry and the Settings route where applicable.

Prior art is the existing Finance launch journeys for Agent entry, confirmation, conclusion, No-Plan, analysis-basis containment and follow-up controls. Extend those journeys rather than creating a second UI harness.

### Visual and architecture verification

- Perform screenshot comparison on the current iPhone Air simulator against the approved design reference for spacing, rounded-card hierarchy, hairlines, colours, message alignment, composer geometry and Tab Bar absence. This is visual QA, not a substitute for behavioural assertions.
- Keep the existing source-level architecture gate that Views do not construct model transports, assemble Provider URLs or bypass Repository.
- Keep all Core golden-parity tests unchanged. A required Core test change is evidence that the implementation crossed the agreed boundary and must be reconsidered.
- Run the default offline Finance scheme; live Provider tests remain opt-in and are not required to prove this feature.

## Out of Scope

- Reintroducing MA5, MA20, MA60, annualised volatility, volume ratio or other obsolete design-sample indicators.
- Changing EMA20/ATR14, 逐棒几何, structure features, direction voting, 阶段一闸门, 阶段二安全闸门 or any other imported Core algorithm.
- Removing or weakening the one-time outbound-data confirmation, keychain protection, HTTPS enforcement, disclaimer or reference-plan boundary.
- Adding a real API-key test request to every analysis-page entry. The existing explicit connection-test action in Settings remains separate.
- Fixing or expanding the trading-calendar holiday tables. Calendar uncertainty and false-positive continuity findings remain diagnosable but non-blocking.
- Bypassing Repository, forcing a fresh Provider request on every entry, or changing the existing short-lived market-data cache policy.
- Persisting chat history, restoring a previous transcript, supporting parallel follow-up requests or queuing questions during base analysis.
- Restoring cross-entry analysis results, even when stock, day, model and stance are unchanged.
- Adding peer/sector cross-sectional data, new model providers, Anthropic-native transport, local inference or model-selection changes.
- Linking a reference plan to the paper-trading order form or making it executable.
- Redesigning the code-input page, stock-detail page, Settings configuration flow or detailed 分析依据 tables beyond the integration needed for the new analysis page.

## Further Notes

- The screenshot failure that initiated this work showed a `continuity_gap` between 2026-02-13 and 2026-02-24. The current calendar likely treated part of the Spring Festival closure as expected trading days. This supports making continuity diagnostic rather than blocking, but this spec does not declare the calendar correct or fix it.
- The product intentionally accepts another model charge on every new analysis-page entry. Repository caching still limits redundant public-market requests, and leaving the page still cancels in-flight work.
- Fewer than 20 usable bars is not a data-quality No-Plan and not a transport failure. It is a completed partial local analysis with model stages skipped; because no base model diagnosis exists, follow-up sending remains unavailable in that state.
- Data-quality issue codes remain valuable for warnings, diagnostics and support. The implementation should change their routing effect, not erase observability.
- This spec was synthesized from the confirmed `grill-me` decision tree on 2026-08-14. All listed choices were explicitly accepted, including the decision not to restore prior analysis results.
