# 04 — 智能分析设置与凭据存储

**What to build:** 用户在设置里看到一个新的「智能分析」分组，可以选择大模型服务商、模型和决策档位，并看到自己的 API Key 以掩码形式登记在案。选服务商时自动带出该服务商的默认端点与默认模型；模型可以从一份已知可用的清单里挑，也可以按一下按钮从服务商那里拉取最新清单合并进来。Key 存在 iOS 钥匙串里，不在偏好设置里，也不随备份或 iCloud 同步走。

**Blocked by:** 02 — 引擎移植与黄金样本对拍。

**Status:** resolved

阻塞的是 02 而非 03：服务商档案来自移植进来的 Core，与 K 线链路无关。**本票与 03 可并行。**

服务商清单、默认端点、默认模型、已知可用模型列表与上下文窗口**全部以移植进来的服务商档案为准**。设计稿中的服务商与模型清单已过期，作废；仅保留其交互形式（设置行点击轮换）。

- [x] 设置出现「智能分析」分组，沿用既有设置分组与导航行的形制
- [x] 可选择服务商；切换服务商时带出该服务商的默认端点与默认模型
- [x] 可自填基址；**非 HTTPS 一律拒绝**并给出原因
- [x] Claude 档案的端点为空，设置页明确提示需自填 OpenAI 兼容网关、官方端点暂不支持
- [x] 可从已知可用清单中选择模型
- [x] 「刷新模型列表」为按钮触发，不自动拉取；成功则与内置清单**合并去重**，失败则保留内置清单并提示一行；结果只存内存不落盘
- [x] 可选择决策档位，默认为最保守的一档
- [x] API Key 存入钥匙串，可访问性为「解锁后可访问且**仅限本机**」——不得使用会同步到 iCloud 钥匙串与备份的等级
- [x] 设置行显示 Key 的掩码形式；未设置时显示未设置
- [x] 可删除已存的 Key
- [x] Key 不进偏好设置、不进日志、不进诊断导出
- [x] 分组脚注说明 Key 的存储位置与边界
- [x] 契约测试覆盖：钥匙串写入 / 存在性读取 / 掩码 / 删除，以及**读取原文的路径不存在**
- [x] 新增控件具备无障碍标签与稳定标识

## Comments

- 2026-08-13 主调度指派：本票使用 `grok-4.6`、`xhigh`。它同时跨越设置 UI、ProviderProfile 权威档案、HTTPS/模型列表网络边界、UserDefaults 非密配置与 Keychain 本机凭据边界；爆炸半径中高、决策密度高，尤其任何明文回读或错误可访问性等级都会破坏安全承诺，因此需要最高推理强度维持跨层不变量。
- 本票不拆分，使用 `/implement --effort 4`，由通用正确性、凭据安全、测试边界、规格/范围四类评审覆盖。必须先读 `ProviderProfile.swift`、`AgentCoreConfiguration.swift`、`MeView.swift`、`FinanceApp.swift`、`PrivacyDiagnostics.swift` 及既有设置/隐私测试；服务商、默认端点、默认模型、已知模型与上下文窗口只取自移植档案，设计稿清单不得复活。05 的 API Key 输入/显隐/测试连接 sheet 不在本票范围，发现相关需求只记 Comments。
- 2026-08-13 实现交接（05）：API Key 行标识为 `settings.row.smart-analysis.api-key`，本票只刷新掩码/未设置，不呈现 sheet。保存走 `AgentCredentialStore.save(_:for:)`，存在性与持久掩码走 `status(for:)`（属性/Label，不读 secret data）。删除行已是 `settings.row.smart-analysis.api-key.delete`。禁止新增 `read/load/get/fetch` 类返回 `String`/`Data` 的产品 API。测试连接应对具体 `URLRequest` 调用 `AgentCredentialStore.authorize`，区分鉴权失败与网络失败，且不得记录 `Authorization`。Sheet 重开必须空输入框；占位符可用 `status.mask`。官方 Anthropic 端点仍不支持，不要回填。
- 2026-08-13 实现交接（06）：服务商/基址/模型/档位/上下文窗口以 `AgentSettingsStore` 为准，可用 `coreSettings()`；不要用 `AgentCoreSettings()` / `AgentGeneralSettings()` 的类型默认档位（机械移植默认仍是 `balanced`，产品默认是 `conservative`）。`ProviderSettings.apiKey` 不得从 Keychain 读出后写入可持久化状态。Core `LLMClient` 仍从 `provider.apiKey` 组装请求头，06 需要 Bridge 包装流式调用并用 `authorize` 写头，不能为此发明明文回读 API。调用模型前做 Bridge HTTPS 校验；K 线必须走 03 的 `RepositoryKlineQualityPipeline.fetchAndEvaluate`（传入 `AppSettings.repository`）。

## Answer

本票交付智能分析设置闭环及 Bridge 配置边界：`AgentSettingsStore` 只把服务商、HTTPS 基址、模型、上下文窗口和决策档位写入 namespaced UserDefaults，服务商与内置模型直接取自移植 Core 的 `ProviderKind` 档案，产品首次档位为 `conservative`，Core 的机械移植默认 `balanced` 保持不动。设置根页新增「智能分析」分组，详情页支持服务商、基址、模型与档位选择；刷新模型列表只由按钮触发，远端结果在内存中与内置清单稳定合并去重，失败保留既有候选并显示一行原因。Claude 不回填官方 Anthropic 端点，界面明确要求自填 HTTPS 的 OpenAI 兼容网关。

凭据由 `AgentCredentialStore` 按服务商存入 iOS Keychain，使用 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，不设置同步或共享 access group。存在性与掩码只读 Keychain 属性且明确 `kSecReturnData = false`；产品没有返回明文 `String`/`Data` 的读取 API，只有对具体 `URLRequest` 注入 Bearer 头的 `authorize` 边界。设置行只显示「未设置」或持久掩码并可删除，Key 不进入偏好设置、日志或诊断。本票没有实现 05 的 Key 输入/显隐/测试连接 sheet，也没有实现 06 的分析编排；DataSources、Services 与移植 Core 均为零改动。

实现使用 `grok-4.6 / xhigh`，本票不拆分，`/implement --effort 4` 覆盖通用正确性、凭据安全、测试边界和规格/范围。首轮评审发现模型刷新跨服务商竞态、重选当前服务商误清自定义配置、详情页首帧误报基址为空，以及签名设置破坏仓库身份门禁；同一实现会话修复后，第二轮五轴复审均为 0 open。主调度随后拒绝约 536 行的工程文件无语义重排，原会话把 `project.pbxproj` 收敛为 16 行新增、11 行删除，只保留测试注册、Views 同步组和 Finance Debug / FinanceTests Debug 的本地 ad-hoc 签名；Release 与 FinanceUITests 仍禁止签名，`Scripts/validate_project_identity.sh` 通过。

最终独立验收由全新 `grok-4.6 / xhigh` 会话在 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）执行。Debug 构建成功，结果包为 `/tmp/finance-ticket04-independent-build.xcresult`；完整 `Finance` scheme 结果包 `/tmp/finance-ticket04-independent-full.xcresult` 为总计 205、通过 202、跳过 3、失败 0、预期失败 0，结果 `Passed`。主调度直接重读结果包得到相同数字，并复核 `git diff --check`、项目身份脚本和禁改目录；抽查 Keychain 无明文状态读取、Provider 权威清单、异步刷新世代保护及 05/06 范围边界均与验收项一致。
