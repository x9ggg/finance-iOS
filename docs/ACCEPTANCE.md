# Finance 验收记录

本文记录可重复执行的工程门禁。功能范围以 [产品能力矩阵](CAPABILITY_MATRIX.md) 为准。

## 工具链

- SwiftUI 应用，最低部署版本 iOS 17。
- 默认 `Finance` scheme：领域契约与 fixture 驱动的 UI 旅程；不访问公网。
- `FinanceLiveTests`：独立 opt-in 公网验证，不属于日常门禁。

## 发布门禁

- View 与 Component 只经 `AppSettings.repository` 获取数据；不得构造 Provider URL 或解析响应。
- 发布树不包含测试 fixture；`UITEST_*` 钩子必须在 `#if DEBUG` 内。
- 涨跌颜色和其他 UI 颜色经设计令牌路由；根部锁定产品指定字号。
- Loading、fresh、delayed、cached、stale、offline、unsupported、failed 使用统一闭合状态模型。
- 缺失字段、来源或时间必须留空或显示真实状态，禁止伪造数值和行情序列。
- 英文目录必须覆盖所有本地化条目。

## 可重复命令

```sh
./Scripts/validate_release_gates.sh
xcodebuild -project Finance.xcodeproj -scheme Finance \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
xcodebuild -project Finance.xcodeproj -scheme Finance \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Release 冷启动门禁使用 Release 优化和 `ENABLE_TESTABILITY=YES` 编译测试目标；其结果应与同机基线对照，不能因运行时本身的固定开销误判产品回归。

## 契约、性能与发布验收

- 每来源 2 秒、总计 6 秒的快照预算由架构测试覆盖。
- 默认 scheme 与公网测试 scheme 分离。
- 架构、产品能力、数据源与隐私文档必须存在且不含完整请求 URL、认证材料或 fixture 内容。
- iPhone 与 iPad 的 UI 旅程覆盖壳层、辅助功能、英文环境、导航和真实空态。
- 智能分析：Views 不直接构造 `LLMClient`、不拼接服务商地址、不绕过 Repository 取 K 线；首次确认页必须能点开「查看本次将发送的完整内容」并看到非空载荷。领域词表见根目录 `CONTEXT.md`。

## 最新结果

Finance Agent 收口后的默认 `Finance` 全量测试（iPhone 17 Pro，UDID `0B36D03F-F877-4928-BA62-C6DCD6D04A3E`）：267 项中 264 通过、3 条条件跳过、0 失败。结果包 `/tmp/finance-ticket11-full.xcresult`。条件跳过为 Release 专项、iPad 专项或 opt-in 公网旅程；常规验收不运行 `FinanceLiveTests`。
