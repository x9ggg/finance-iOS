# 05 — API Key sheet 与测试连接

**What to build:** 用户点设置里的 API Key 一行，从底部升起一张输入面板：粘贴或输入密钥、按眼睛切换显隐、一键清空、按「测试连接」发一个最小请求确认这把钥匙真的能用，然后存进钥匙串。测试连接会区分「钥匙不对」和「网络不通」——用户不必猜自己该改哪个。再次打开这张面板时输入框是**空的**：已存的密钥只能覆盖或删除，不能被读回来看。

**Blocked by:** 04 — 智能分析设置与凭据存储。

**Status:** resolved

不可读回明文是一条安全裁决而非疏漏：读回是纯增的攻击面，没有对应的用户收益。界面上的显隐切换只作用于**本次输入的草稿**。

- [x] 底部面板可从设置的 API Key 行打开
- [x] 面板显示当前服务商
- [x] 输入框支持粘贴与输入，默认遮蔽
- [x] 显隐切换只影响本次草稿
- [x] 一键清空
- [x] 「测试连接」发出一个最小规模的真实请求
- [x] 测试结果区分鉴权失败与网络失败，并展示可辨识的结果信息
- [x] 测试进行中有明确的进行态
- [x] 「存入钥匙串」保存草稿；未输入时保存按钮为不可用态
- [x] **再次打开面板时输入框为空**，占位符提示，已存密钥不回填、不可查看
- [x] 面板脚注准确描述存储位置与边界，与实际使用的可访问性等级一致
- [x] UI 旅程测试覆盖：打开、输入、测试、保存，以及**重开后输入框为空**
- [x] 面板内控件具备无障碍标签与稳定标识

## Comments

- 2026-08-13 主调度规划：本票不就地拆分。它是围绕一张 sheet 的单一用户闭环，虽同时包含草稿显隐、真实 HTTPS 连接测试、错误分类与 Keychain 覆盖保存，但边界已经由 04 的 `AgentCredentialStore`、`AgentEndpointURL`、`AgentSettingsStore` 和稳定 API Key 行标识定型；拆开会让“测试本次草稿后再保存”失去可独立验收的完整语义。
- `/implement` 配置 4 名评审员：通用正确性、凭据安全、UI 旅程/测试边界、规格与范围。必须先读 04 的 Comments/Answer、`AgentCredentialStore.swift`、`AgentEndpointURL.swift`、`AgentSettingsStore.swift`、`AgentModelCatalog.swift`、`SmartAnalysisSettingsView.swift`、`MeView.swift`、`FinanceAgentSettingsAndCredentialsTests.swift`、`FinanceLaunchUITests.swift` 与 `FinalAcceptanceTests.swift`。实现必须用当前内存草稿做最小真实 HTTPS 请求，不能为了测试连接新增明文读回 API、网络协议注入点或测试数据源；重开 sheet 必须重新创建空草稿，显隐状态也回到遮蔽。06 的入口、出境确认、分析编排与流式结论不在本票范围，发现只记 Comments。
- 2026-08-13 实现交接（06）：已存 Key 的请求只可走 `AgentCredentialStore.authorize(_:for:)`，不得新增明文 read/load/get/fetch API。`AgentSettingsStore.coreSettings().provider.apiKey` 保持空；06 使用 `coreSettings()` 的产品档位，不用 Core 类型默认档位。模型调用前做 Bridge HTTPS 校验；K 线走 `AppSettings.repository` / `RepositoryKlineQualityPipeline`。05 测试的是未保存草稿，06 不得把 save-then-test 模式带入编排。05 未实现入口、出境确认、编排、流式结论。

## Answer

本票交付 API Key 输入与连接验证闭环：设置页 API Key 行打开独立底部面板，每次呈现都创建空白、默认遮蔽的内存草稿；显隐与清空只操作该草稿，已存凭据的持久掩码只作为占位提示，绝不回填。面板显示当前服务商，具备稳定无障碍标识与中英本地化；脚注明确 Keychain 使用 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`、仅限本机且不参与 iCloud 同步或备份。保存继续复用 04 的 `AgentCredentialStore`，产品仍无明文 read/load/get/fetch API，`coreSettings().provider.apiKey` 保持为空。

「测试连接」用当前未保存草稿直接向经 `AgentEndpointURL` 验证后的 `/models` 发出真实、最小的 HTTPS Bearer 请求，不经过 save-then-test，也未新增 URLProtocol、网络协议或测试数据源接缝。结果区分成功、401/403 鉴权失败、网络/非 HTTP 失败与其它 HTTP 服务错误；进行中禁用输入、测试与保存，草稿变化或面板消失会让旧异步结果失效。UI 旅程覆盖打开、输入、真实闭端口网络测试、保存、重开后严格验证空草稿并清理测试 Keychain。06 的入口、出境确认、编排和流式结论均未实现；DataSources、Services、移植 Core 与工程文件相对 04 基线零改动。

实现由全新 `grok-4.6 / xhigh` 会话完成，本票不拆分，`/implement --effort 4` 覆盖通用正确性、凭据安全、UI 旅程/测试边界和规格/范围。首轮评审共收敛 8 项问题与建议，包括重开空值断言、草稿变化后的旧结果作废、测试代际保护和测试清理；同一实现会话补齐后第二轮四轴均为 0 open。主调度因实现报告声称存在 06 交接 Comment、而票据当时未落盘而拒收一次；原实现会话只补交接记录，未再修改代码或测试。

最终独立验收由另一全新 `grok-4.6 / xhigh` 会话在 iPhone 17 Pro（iOS 26.5，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）执行。Debug 构建成功，结果包为 `/tmp/finance-ticket05-independent-build.xcresult`；完整 `Finance` scheme 结果包 `/tmp/finance-ticket05-independent-full.xcresult` 为总计 214、通过 211、跳过 3、失败 0、预期失败 0，结果 `Passed`。主调度直接重读两个结果包得到相同设备、构建与测试结果，并复核 `git diff --check`、`Scripts/validate_project_identity.sh`、禁改目录和工程文件；抽查空草稿重开断言、持久掩码仅作 placeholder、无明文凭据读取 API、真实 HTTPS 分类及异步代际保护均与验收项一致。
