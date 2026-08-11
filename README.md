# Finance

一款原生 SwiftUI 行情与模拟交易应用，覆盖沪深港美报价、图表、市场发现、财经资讯、自选、模拟账户和数据来源诊断。

- 平台：iOS 17+、Swift 5 语言模式、SwiftUI；不依赖第三方 SDK 或 CocoaPods。
- 数据：通过统一 Repository 按能力路由东方财富、腾讯财经、Yahoo Finance 与新浪的公开数据；界面不直接拼接 URL 或解析响应。
- 可靠性：核心快照每来源 2 秒、总计 6 秒预算；自动回退、负缓存、熔断与 stale-while-revalidate 均由数据层处理。
- 表现：五区自绘导航、设计令牌、深浅外观、固定显示字号和辅助功能标识。

行情可能延迟，仅供学习和研究参考，不构成投资建议。

## 运行

```bash
open Finance.xcodeproj

xcodebuild -project Finance.xcodeproj -scheme Finance \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```

默认 `Finance` scheme 使用离线领域契约和 fixture 驱动的 UI 旅程。公网验证位于独立的 `FinanceLiveTests` scheme，按需运行，不参与常规门禁。

## 目录

```
Finance/
├── App/            入口与五区应用壳层
├── Components/     图表与可复用行情组件
├── DataSources/    Provider 路由、请求与解析
├── Models/         证券、报价、图表与市场内容模型
├── Services/       Repository、缓存、设置、自选和诊断
├── Views/          页面与表现层状态
└── Resources/      本地化与应用资源
```

## 能力与限制

- [产品能力矩阵](docs/CAPABILITY_MATRIX.md)：已交付、部分交付、无公开数据源与按设计下线能力。
- [数据源说明](docs/DATA_SOURCES.md)：公开提供方、能力覆盖与限制。
- [架构与发布门禁](docs/ARCHITECTURE.md)：Repository 边界、状态模型和生产约束。
- [验收记录](docs/ACCEPTANCE.md)：可重复构建、测试、归档与性能证据。
- [隐私与诊断](docs/PRIVACY.md)：脱敏、传输与导出策略。

## 产品约束

- 缺少可靠来源时保留空态、错误态或不支持态，绝不补零值、占位数字或合成走势。
- 涨跌颜色必须经设计令牌和当前用户约定路由。
- 数据源切换、缓存、解析和指标计算均留在数据层；视图仅通过 `AppSettings.repository` 访问数据。
- 所有新界面文案必须同时提供中文和英文。
