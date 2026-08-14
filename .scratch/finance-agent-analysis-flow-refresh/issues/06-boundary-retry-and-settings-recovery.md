# 06 — 失败边界重试与设置修复路径

**What to build:** 用户遇到网络、认证、解码或模型契约失败时，不需要退出并从头再来。页面在对应管线行标明失败，保留已经取得的 K 线和确定性结果，并从真正失败的边界重试；缺少配置时直接引导用户前往设置修复。

**Blocked by:** 08 — 01–03 审查修复门禁（执行顺序前置）.

**Status:** resolved

## Answer

Resolved on 2026-08-15. Implementation `3951b8034b9fa99d2784ab55786569cd5aa62b0f` adds typed retry boundaries, retained validated artifacts, boundary-specific recovery presentation, retry controls, generation isolation, and Settings routing. Fix `c11f03ce684bbcbc7dd044a982ab6dc3aa937a6e` makes a valid configuration saved in Settings start a fresh generation on dismiss, while invalid settings retain the failed configuration state without looping or issuing a model request.

Independent read-only acceptance: **PASS, 0 open findings**. Targeted contracts passed 79/79 and relevant fixture UI journeys passed 15/15 on iPhone 17 Pro (iOS Simulator 26.5, arm64). Results: `/tmp/ticket06-reaccept-unit-20260815.xcresult`, `/tmp/ticket06-reaccept-ui-20260815.xcresult`. The acceptance covered missing configuration (zero Repository/client/model requests), valid Settings recovery, K-line and model-stage retries, safety No-Plan, cancellation, generation isolation and presentation. Core, safety gates, and Repository/Provider boundaries remained unchanged; Live Provider was not run. `Finance/Resources/Localizable.xcstrings` was not changed and remains SHA-256 `6098283a1390cce4eafdc92487c8f026084434d5b80a9d532677de1382911ca6`.

- [x] 本地模型配置缺失时，模型服务配置行显示失败并提供前往设置的操作，不发起模型请求。
- [x] K 线读取、阶段一和阶段二的网络、认证、解码及耗尽契约重试错误映射到各自管线行，而不是统一显示为模糊失败。
- [x] 可恢复错误提供明确重试操作；不可恢复错误给出简短原因和可采取的下一步。
- [x] K 线读取失败的重试重新执行读取，并阻止旧请求晚到后覆盖新状态。
- [x] 阶段一失败的重试复用已验证的 AnalysisSnapshot 和本地特征，不重复读取 K 线。
- [x] 阶段二失败的重试复用已验证的 AnalysisSnapshot、本地特征和已接受的阶段一结果，不重复执行阶段一。
- [x] 模型失败期间已取得的 K 线、3×3 摘要、特征标签和质量诊断继续显示。
- [x] 阶段一 wait/unknown 和阶段二安全闸门 No-Plan 属于正常完成/跳过，不提供技术失败式重试。
- [x] 从设置返回后可开始新的有效尝试，旧失败行不得被直接伪装成完成。
- [x] 追问请求失败时保留唯一用户气泡，并允许在不重复用户消息的情况下重试回答。
- [x] 离开页面会取消当前重试和流式任务，取消本身不显示为用户错误。
- [x] 定向契约测试用可计数的 Repository 与回放客户端证明各边界仅重复必要步骤。
- [x] fixture UI 旅程覆盖失败行、错误说明、重试按钮和前往设置操作。
- [x] 不改变 Core 自带的契约重试上限、程序权威或安全闸门。
