import SwiftUI

// MARK: - 数据源不可用占位

/// 「当前数据源不支持 / 无公开数据源」占位视图。
/// 无可靠公开数据源的能力使用此视图明确标注。
struct DataUnavailableView: View {
    let message: LocalizedStringKey
    var hint: LocalizedStringKey?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "externaldrive.badge.xmark")
                .font(.title2)
                .foregroundColor(.secondary)
            Text(message)
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            if let hint = hint {
                Text(hint)
                    .font(.caption2)
                    .foregroundColor(Color.secondary.opacity(0.8))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

// MARK: - 加载 / 错误

struct LoadingErrorView: View {
    let error: Error
    let retry: () -> Void

    var body: some View {
        if let dsError = error as? DataSourceError,
           case .unsupported = dsError {
            DataUnavailableView(
                message: LocalizedStringKey(dsError.localizedDescription),
                hint: "可在「设置 → 数据源」切换到自动选择或东方财富源")
        } else {
            VStack(spacing: 10) {
                Text(error.localizedDescription)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试", action: retry)
                    .font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
    }
}

// MARK: - 行情列表行

/// 通用股票行：名称/代码 + 最新价 + 涨跌幅胶囊。
/// 通用的紧凑报价行样式。
struct QuoteRow: View {
    let quote: Quote

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(quote.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(quote.security.market.displayName)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.15))
                        .cornerRadius(3)
                    Text(quote.security.code)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            Text(Format.price(quote.lastPrice, market: quote.security.market))
                .font(.system(.subheadline, design: .monospaced).weight(.medium))
            HStack(spacing: 3) {
                Image(systemName: quoteDirectionSymbol(for: quote.changePercent))
                    .font(.caption2.weight(.bold))
                Text(Format.percent(quote.changePercent))
                    .font(.system(.footnote, design: .monospaced).weight(.semibold))
                    .minimumScaleFactor(0.75)
            }
                .foregroundColor(.white)
                .frame(width: 84, height: 28)
                .background(UpDownColor.for_(quote.changePercent))
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(quote.name), \(quote.security.code)"))
        .accessibilityValue(Text("\(Format.price(quote.lastPrice, market: quote.security.market)), \(Format.percent(quote.changePercent))"))
    }
}

// MARK: - 指数卡片

/// 首页与行情页顶部的指数方块。
struct IndexCard: View {
    let quote: Quote

    var body: some View {
        VStack(spacing: 4) {
            Text(quote.name)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
            Text(Format.price(quote.lastPrice, market: quote.security.market))
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .foregroundColor(UpDownColor.for_(quote.changePercent))
            HStack(spacing: 6) {
                Text(Format.change(quote.change, market: quote.security.market))
                Text(Format.percent(quote.changePercent))
            }
            .font(.system(.caption2, design: .monospaced))
            .foregroundColor(UpDownColor.for_(quote.changePercent))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(UpDownColor.for_(quote.changePercent).opacity(0.08))
        .cornerRadius(8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(quote.name))
        .accessibilityValue(Text("\(Format.price(quote.lastPrice, market: quote.security.market)), \(Format.percent(quote.changePercent))"))
    }
}

func quoteDirectionSymbol(for value: Double?) -> String {
    guard let value, value != 0 else { return "minus" }
    return value > 0 ? "arrow.up.right" : "arrow.down.right"
}

// MARK: - Reusable real-data sparkline

private enum SparklinePresentationState {
    case idle
    case loading
    case ready(MinuteChart)
    case empty
    case failed(Error)

    var chart: MinuteChart? {
        guard case .ready(let chart) = self else { return nil }
        return chart
    }
}

@MainActor
private final class SparklineLoader: ObservableObject {
    @Published private(set) var state: SparklinePresentationState = .idle
    private var generation = 0

    func load(security: SecurityID, repository: MarketDataProvider) async {
        generation += 1
        let requestGeneration = generation
        state = .loading
        do {
            let fetched = try await repository.sparklineChart(for: security)
            guard requestGeneration == generation else { return }
            guard !Task.isCancelled else {
                state = .idle
                return
            }
            state = fetched.points.count >= 2 ? .ready(fetched) : .empty
        } catch {
            guard requestGeneration == generation else { return }
            state = Task.isCancelled ? .idle : .failed(error)
        }
    }
}

/// Compact intraday line backed only by the existing `MinuteChart` contract.
/// Its request begins on appearance, so lazy list rows do not fetch off-screen charts.
struct MarketSparklineView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var loader = SparklineLoader()
    @State private var isVisible = false

    let security: SecurityID
    var height: CGFloat = 42
    var showsZeroAxis = false
    var identifierPrefix = "sparkline"

    var body: some View {
        ZStack {
            if let chart = loader.state.chart {
                SparklinePlot(
                    chart: chart,
                    security: security,
                    showsZeroAxis: showsZeroAxis,
                    identifierPrefix: identifierPrefix
                )
            } else {
                Color.clear.accessibilityHidden(true)
            }

            Color.clear
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("走势加载状态"))
                .accessibilityValue(Text(stateAccessibilityValue))
                .accessibilityIdentifier("\(identifierPrefix).state.\(security.id)")
        }
        .frame(height: height)
        .background(SparklineVisibilityReader(isVisible: $isVisible))
        .task(id: "\(settings.dataSourceRaw)-\(isVisible)-\(scenePhase)") {
            guard isVisible, scenePhase == .active else { return }
            while !Task.isCancelled, scenePhase == .active {
                await loader.load(security: security, repository: settings.repository)
                do {
                    try await Task.sleep(for: .seconds(120))
                } catch {
                    break
                }
                guard scenePhase == .active else { break }
            }
        }
    }

    private var stateAccessibilityValue: String {
        switch loader.state {
        case .idle: return ""
        case .loading: return String(localized: "加载中")
        case .ready: return String(localized: "走势可用")
        case .empty: return String(localized: "无走势数据")
        case .failed: return String(localized: "加载失败")
        }
    }
}

/// `LazyVStack.onAppear` can run while a row is still outside the scroll viewport.
/// Track the actual intersection instead so a prefetched row cannot request or
/// render a chart before the user scrolls it into view.
private struct SparklineVisibilityReader: UIViewRepresentable {
    @Binding var isVisible: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SparklineVisibilityView {
        let view = SparklineVisibilityView()
        view.isUserInteractionEnabled = false
        let visibility = $isVisible
        view.onVisibilityChange = { newValue in
            context.coordinator.schedule(visibility, value: newValue)
        }
        return view
    }

    func updateUIView(_ uiView: SparklineVisibilityView, context: Context) {
        let visibility = $isVisible
        uiView.onVisibilityChange = { newValue in
            context.coordinator.schedule(visibility, value: newValue)
        }
        uiView.refreshVisibility()
    }

    static func dismantleUIView(_ uiView: SparklineVisibilityView, coordinator: Coordinator) {
        coordinator.cancelPendingUpdate()
        uiView.onVisibilityChange = nil
        uiView.stopObserving()
    }

    final class Coordinator {
        private var pendingUpdate: DispatchWorkItem?

        func schedule(_ visibility: Binding<Bool>, value: Bool) {
            pendingUpdate?.cancel()
            let update = DispatchWorkItem {
                guard visibility.wrappedValue != value else { return }
                visibility.wrappedValue = value
            }
            pendingUpdate = update
            DispatchQueue.main.async(execute: update)
        }

        func cancelPendingUpdate() {
            pendingUpdate?.cancel()
            pendingUpdate = nil
        }
    }
}

private final class SparklineVisibilityView: UIView {
    var onVisibilityChange: ((Bool) -> Void)?

    private var observedScrollViews: [UIScrollView] = []
    private var scrollObservations: [NSKeyValueObservation] = []
    private var pendingVisibleConfirmation: DispatchWorkItem?
    private var lastVisibility: Bool?

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        attachToScrollView()
        refreshVisibility()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        attachToScrollView()
        refreshVisibility()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        attachToScrollView()
        refreshVisibility()
    }

    func refreshVisibility() {
        guard calculatedVisibility else {
            pendingVisibleConfirmation?.cancel()
            pendingVisibleConfirmation = nil
            publish(false)
            return
        }
        guard lastVisibility != true, pendingVisibleConfirmation == nil else { return }

        // SwiftUI can briefly place a newly prefetched representable at the
        // origin before assigning its final off-screen frame. Confirm on the
        // next run-loop turn so that transient layout never starts a request.
        let confirmation = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingVisibleConfirmation = nil
            self.publish(self.calculatedVisibility)
        }
        pendingVisibleConfirmation = confirmation
        DispatchQueue.main.async(execute: confirmation)
    }

    func stopObserving() {
        pendingVisibleConfirmation?.cancel()
        pendingVisibleConfirmation = nil
        scrollObservations.removeAll()
        observedScrollViews.removeAll()
        publish(false)
    }

    private var calculatedVisibility: Bool {
        guard let window, !bounds.isEmpty, !isHidden, alpha > 0 else { return false }
        var visibleFrame = window.convert(bounds, from: self).intersection(window.bounds)
        for scrollView in observedScrollViews {
            let scrollViewport = window.convert(scrollView.bounds, from: scrollView)
            visibleFrame = visibleFrame.intersection(scrollViewport)
        }
        return isMeaningfullyVisible(visibleFrame)
    }

    private func isMeaningfullyVisible(_ intersection: CGRect) -> Bool {
        guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else { return false }
        let totalArea = bounds.width * bounds.height
        return totalArea > 0 && intersection.width * intersection.height >= totalArea * 0.5
    }

    private func attachToScrollView() {
        let ancestorScrollViews = sequence(first: superview, next: { $0?.superview })
            .compactMap { $0 as? UIScrollView }
        guard ancestorScrollViews.map(ObjectIdentifier.init) != observedScrollViews.map(ObjectIdentifier.init) else {
            return
        }

        stopObserving()
        observedScrollViews = ancestorScrollViews
        scrollObservations = ancestorScrollViews.flatMap { scrollView in
            [
                scrollView.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.refreshVisibility() }
                },
                scrollView.observe(\.bounds, options: [.new]) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.refreshVisibility() }
                },
            ]
        }
    }

    private func publish(_ isVisible: Bool) {
        guard lastVisibility != isVisible else { return }
        lastVisibility = isVisible
        onVisibilityChange?(isVisible)
    }
}

private struct SparklinePlot: View {
    let chart: MinuteChart
    let security: SecurityID
    let showsZeroAxis: Bool
    let identifierPrefix: String

    private var prices: [Double] { chart.points.map(\.price) }
    private var direction: Double? {
        guard let last = prices.last else { return nil }
        return last - chart.prevClose
    }

    var body: some View {
        GeometryReader { proxy in
            let domain = priceDomain
            ZStack {
                if showsZeroAxis {
                    Path { path in
                        let y = verticalPosition(
                            chart.prevClose,
                            domain: domain,
                            height: proxy.size.height
                        )
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: proxy.size.width, y: y))
                    }
                    .stroke(DesignTokens.line2, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("昨收零轴"))
                    .accessibilityIdentifier("\(identifierPrefix).zero.\(security.id)")
                }

                Path { path in
                    for (index, price) in prices.enumerated() {
                        let x = proxy.size.width * CGFloat(index) / CGFloat(max(prices.count - 1, 1))
                        let y = verticalPosition(price, domain: domain, height: proxy.size.height)
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(UpDownColor.for_(direction), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("当日走势"))
                .accessibilityValue(Text(accessibilityValue))
                .accessibilityIdentifier("\(identifierPrefix).\(security.id)")
            }
        }
    }

    private var priceDomain: ClosedRange<Double> {
        let values = prices + (showsZeroAxis ? [chart.prevClose] : [])
        let minimum = values.min() ?? chart.prevClose
        let maximum = values.max() ?? chart.prevClose
        guard minimum != maximum else {
            let padding = max(abs(minimum) * 0.001, 0.01)
            return (minimum - padding)...(maximum + padding)
        }
        let padding = (maximum - minimum) * 0.08
        return (minimum - padding)...(maximum + padding)
    }

    private func verticalPosition(
        _ price: Double,
        domain: ClosedRange<Double>,
        height: CGFloat
    ) -> CGFloat {
        let span = max(domain.upperBound - domain.lowerBound, .leastNonzeroMagnitude)
        let normalized = (price - domain.lowerBound) / span
        return height * CGFloat(1 - normalized)
    }

    private var accessibilityValue: String {
        guard let first = prices.first, let last = prices.last else { return "" }
        return "\(Format.price(first, market: security.market)), \(Format.price(last, market: security.market))"
    }
}

// MARK: - 快照来源与新鲜度

struct QuoteObservationView: View {
    let observation: SourceObservation

    private var presentation: LoadPresentationState {
        LoadPresentationState.from(observation: observation)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 12) {
                Label {
                    Text(LocalizedStringKey(observation.source.displayName))
                } icon: {
                    Image(systemName: "network")
                }
                Label(freshnessPresentation.title, systemImage: freshnessPresentation.icon)
                presentationBadge
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.medium))

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { timestamps }
                VStack(alignment: .leading, spacing: 3) { timestamps }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("load.state.\(presentation.rawValue)")
    }

    @ViewBuilder
    private var presentationBadge: some View {
        switch presentation {
        case .cached:
            Label("缓存", systemImage: "clock.arrow.circlepath")
                .foregroundStyle(.orange)
        case .offline:
            Label("离线缓存", systemImage: "wifi.slash")
                .foregroundStyle(.orange)
        case .delayed:
            Label("延迟", systemImage: "timer")
                .foregroundStyle(.orange)
        case .stale:
            Label("过期", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        case .fresh, .loading, .unsupported, .failed:
            EmptyView()
        }
    }

    @ViewBuilder
    private var timestamps: some View {
        if let observedAt = observation.observedAt {
            HStack(spacing: 3) {
                Text("观测")
                Text(observedAt.formatted(date: .omitted, time: .standard))
            }
        } else {
            Text("观测时间未知")
        }
        HStack(spacing: 3) {
            Text("接收")
            Text(observation.receivedAt.formatted(date: .omitted, time: .standard))
        }
        delayText
        marketStatusText
    }

    private var freshnessPresentation: (title: LocalizedStringKey, icon: String) {
        // Prefer closed-session presentation when the market is closed; otherwise
        // align the primary label with the unified LoadPresentationState.
        switch presentation {
        case .fresh:
            if observation.freshness == .closed {
                return ("已收盘", "moon.zzz.fill")
            }
            return ("数据新鲜", "checkmark.circle.fill")
        case .stale: return ("数据过期", "exclamationmark.triangle.fill")
        case .delayed: return ("延迟数据", "timer")
        case .cached: return ("缓存", "clock.arrow.circlepath")
        case .offline: return ("离线缓存", "wifi.slash")
        case .loading: return ("加载中", "arrow.triangle.2.circlepath")
        case .unsupported: return ("不支持", "exclamationmark.circle")
        case .failed: return ("加载失败", "xmark.octagon")
        }
    }

    @ViewBuilder
    private var delayText: some View {
        switch observation.delay {
        case .bestEffort:
            Text("尽力实时")
        case .delayed(let minutes):
            if let minutes {
                HStack(spacing: 2) {
                    Text("延迟约")
                    Text(minutes, format: .number)
                    Text("分钟")
                }
            } else {
                Text("延迟未知")
            }
        case .unknown:
            Text("延迟未知")
        }
    }

    private var marketStatusText: Text {
        switch observation.marketStatus {
        case .preMarket: return Text("盘前")
        case .open: return Text("交易中")
        case .breakTime: return Text("午间休市")
        case .closed: return Text("休市")
        case .unknown: return Text("状态未知")
        }
    }
}

// MARK: - 惰性目标视图

/// NavigationLink 的目标视图在 iOS 15 会被急切构造（长列表每行都会预建一个详情页），
/// 用闭包包一层推迟到真正跳转时再构造。
struct LazyView<Content: View>: View {
    private let build: () -> Content

    init(_ build: @autoclosure @escaping () -> Content) {
        self.build = build
    }

    var body: Content { build() }
}

// MARK: - 详情跳转包装

/// 点击任意行情行进入个股详情。
struct QuoteNavigationLink<Content: View>: View {
    let security: SecurityID
    let name: String
    @ViewBuilder var content: Content

    var body: some View {
        NavigationLink {
            LazyView(StockDetailView(security: security, name: name))
        } label: {
            content
        }
        .buttonStyle(.plain)
    }
}
