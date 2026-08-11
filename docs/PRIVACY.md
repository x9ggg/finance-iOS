# Nine finance 隐私与诊断规则

本文与应用内「隐私说明」「数据来源与限制」保持一致。规则约束代码、文档、日志、fixtures 和用户可导出的诊断摘要。

## 产品承诺

- 无第三方分析、广告、崩溃上报或行为跟踪 SDK。
- 全部网络请求使用 HTTPS 与系统默认证书校验；`Info.plist` 不配置全局 ATS 放行或证书绕过。
- 生产界面不展示模拟行情；不可用能力保留说明入口，不伪造字段。

## 日志

- 使用 Apple `Logger` / OSLog，消息在写入前经过 `PrivacyRedactor` 脱敏，并对敏感载荷使用 `privacy: .private`。
- **不得**记录：完整请求 URL、查询串、Cookie、Authorization、响应正文、完整自选列表、设备标识（IDFA/IDFV/UUID）、主机或证书材料。
- 允许记录：粗粒度错误类别（network / timeout / parse / unsupported / rate_limited）、Provider 显示名、能力名、时间戳。

## 诊断导出

用户可在「设置 → 隐私与诊断」清理缓存并导出脱敏摘要。摘要仅含：

| 字段 | 说明 |
| --- | --- |
| 生成时间 | ISO-8601 |
| 应用版本 / Build | 来自 Bundle |
| 数据源模式 | automatic / eastmoney / tencent / yahoo |
| 缓存计数 | 命中条目数与失败负缓存数 |
| Provider 健康 | 显示名 + 粗粒度错误类别计数 |
| 最近错误类别 | 有限环形缓冲中的类别名 |

导出文本再次经过 `PrivacyRedactor`，并由 `SensitiveContentPolicy` 在测试中断言不得含完整 URL、鉴权或设备标识。

## 无源目录

`UnsupportedCapabilityCatalog` 为 Level-2、期权、期货、沪伦通、路演、厂商专有指标、实时推送等保留可发现条目。每条说明包含：

1. 原接口类型（Request / 模型名，不含连接信息）
2. 功能目的
3. 所需字段
4. 缺失字段
5. 缺失原因
6. 可能替代来源（仅提供方/授权类型，不含敏感端点）

目录状态须与产品能力矩阵、`DATA_SOURCES.md` 中的无源项一致。

## 文档与夹具

- 产品能力矩阵与数据源说明禁止完整 `http(s)://` 端点 URL。
- 可写公开提供方域名标识（如 `eastmoney.com`），不得写带 path/query 的完整接口。
- 测试夹具只保留最小字段；禁止提交抓包原文、证书或密钥。

## 与代码的对应

| 规则 | 实现 |
| --- | --- |
| 敏感判定 | `SensitiveContentPolicy` |
| 脱敏 | `PrivacyRedactor` |
| 本地日志 | `AppPrivacyLogger` |
| 诊断事件 | `DiagnosticEventStore` / `DiagnosticReportBuilder` |
| 无源目录 | `UnsupportedCapabilityCatalog` |
| HTTPS-only | `HTTPClient.get` |
| 清缓存 | `ResponseCache.clearAll` |
