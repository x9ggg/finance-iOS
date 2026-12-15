import SwiftUI
import UIKit

/// UIKit owns the chart inspection recognizer so it can explicitly yield to
/// the navigation controller's real interactive-pop recognizer at the edge.
/// Away from the edge, interactive-pop fails immediately and the chart keeps
/// its existing long-press-and-drag inspection behavior.
struct ChartInspectionGestureOverlay: UIViewRepresentable {
    let onUpdate: (CGPoint, UIGestureRecognizer.State) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onUpdate: onUpdate)
    }

    func makeUIView(context: Context) -> GestureView {
        GestureView(coordinator: context.coordinator)
    }

    func updateUIView(_ view: GestureView, context: Context) {
        context.coordinator.onUpdate = onUpdate
        view.prioritizeSystemInteractivePop()
    }

    @MainActor
    final class Coordinator: NSObject {
        var onUpdate: (CGPoint, UIGestureRecognizer.State) -> Void

        init(onUpdate: @escaping (CGPoint, UIGestureRecognizer.State) -> Void) {
            self.onUpdate = onUpdate
        }

        @objc func inspect(_ recognizer: UILongPressGestureRecognizer) {
            onUpdate(recognizer.location(in: recognizer.view), recognizer.state)
        }
    }

    final class GestureView: UIView {
        private let inspectionRecognizer: UILongPressGestureRecognizer
        private weak var prioritizedPopRecognizer: UIGestureRecognizer?

        init(coordinator: Coordinator) {
            inspectionRecognizer = UILongPressGestureRecognizer(
                target: coordinator,
                action: #selector(Coordinator.inspect(_:))
            )
            super.init(frame: .zero)
            backgroundColor = .clear
            isOpaque = false
            inspectionRecognizer.minimumPressDuration = 0.2
            inspectionRecognizer.cancelsTouchesInView = false
            addGestureRecognizer(inspectionRecognizer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            prioritizeSystemInteractivePop()
        }

        func prioritizeSystemInteractivePop() {
            guard let navigationController = nearestNavigationController(),
                  let popRecognizer = navigationController.interactivePopGestureRecognizer,
                  prioritizedPopRecognizer !== popRecognizer else { return }
            inspectionRecognizer.require(toFail: popRecognizer)
            prioritizedPopRecognizer = popRecognizer
        }

        private func nearestNavigationController() -> UINavigationController? {
            var responder: UIResponder? = self
            while let current = responder {
                if let controller = current as? UIViewController,
                   let navigationController = controller.navigationController {
                    return navigationController
                }
                responder = current.next
            }
            return nil
        }
    }
}

/// 分时图（Canvas 自绘）：
/// 价格线 + 均价线 + 涨跌区域渐变 + 底部成交量柱 + 左右轴标签
/// + 长按十字线查价（拖动实时更新；普通滑动仍交给外层 ScrollView）。
struct MinuteChartView: View {
    let chart: MinuteChart
    /// 布局在 init 一次算好（含 Calendar 调用与 O(n) 槽位表）；
    /// 拖动十字线时子视图每帧重渲染，但不会重跑 init，避免手势卡顿
    private let chartLayout: MinuteChartLayout
    private let points: [MinutePoint]

    @State private var selectedIndex: Int?

    private static let volumeHeightRatio: CGFloat = 0.25
    private static let legendHeight: CGFloat = 16

    init(chart: MinuteChart) {
        let sanitized = ChartSeriesSanitizer.sanitizeMinutePoints(chart.points)
        self.chart = MinuteChart(prevClose: chart.prevClose, points: sanitized, market: chart.market)
        self.points = sanitized
        self.chartLayout = MinuteChartLayout.compute(points: sanitized, market: chart.market)
    }

    var body: some View {
        VStack(spacing: 2) {
            selectionLegend
                .frame(height: Self.legendHeight)
            GeometryReader { geo in
                let priceHeight = geo.size.height * (1 - Self.volumeHeightRatio) - 14
                Canvas { context, size in
                    draw(context: context, size: size, priceHeight: priceHeight)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                // 长按激活十字线，随后拖动实时更新；直接滑动仍交给外层 ScrollView
                .overlay {
                    ChartInspectionGestureOverlay { location, state in
                        switch state {
                        case .began:
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            updateSelection(atX: location.x, width: geo.size.width)
                        case .changed:
                            updateSelection(atX: location.x, width: geo.size.width)
                        case .ended, .cancelled, .failed:
                            selectedIndex = nil
                        default:
                            break
                        }
                    }
                }
            }
        }
        .onChange(of: points.count) { _, newCount in
            selectedIndex = ChartSelection.clamped(selectedIndex, count: newCount)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(chartSummaryLabel))
        .accessibilityValue(Text(selectionAccessibilityValue))
        .accessibilityHint(Text("长按并拖动可查询任意时点"))
        .accessibilityIdentifier("detail.chart.minute")
    }

    private func updateSelection(atX x: CGFloat, width: CGFloat) {
        let index = chartLayout.nearestIndex(atX: x, width: width)
        let clamped = ChartSelection.clamped(index, count: points.count)
        if selectedIndex != clamped { selectedIndex = clamped }
    }

    private var chartSummaryLabel: String {
        let dayCount = max(chartLayout.days.count, 1)
        if dayCount > 1 {
            return "五日分时图，共\(points.count)个采样点"
        }
        return "分时图，共\(points.count)个采样点"
    }

    private var selectionAccessibilityValue: String {
        if let index = selectedIndex,
           let inspection = MinuteInspection.make(chart: chart, index: index) {
            return inspection.accessibilitySummary
        }
        if let last = points.last {
            let change = chart.prevClose > 0
                ? Format.percent((last.price - chart.prevClose) / chart.prevClose * 100)
                : Format.price(last.price, market: chart.market)
            return "最新 \(Format.price(last.price, market: chart.market)), \(change)"
        }
        return "暂无分时数据"
    }

    // MARK: - 查价图例

    @ViewBuilder
    private var selectionLegend: some View {
        if let index = selectedIndex,
           let inspection = MinuteInspection.make(chart: chart, index: index) {
            HStack(spacing: 8) {
                Text(Self.timeLabel(inspection.time, market: chart.market, multiDay: chartLayout.days.count > 1))
                    .foregroundColor(.secondary)
                Text(Format.price(inspection.price, market: chart.market))
                    .foregroundColor(UpDownColor.comparing(inspection.price, to: chart.prevClose))
                if let change = inspection.changePercent {
                    Text(Format.percent(change))
                        .foregroundColor(UpDownColor.comparing(inspection.price, to: chart.prevClose))
                }
                if let avg = inspection.avgPrice {
                    Text("均 " + Format.price(avg, market: chart.market))
                        .foregroundColor(.orange)
                }
                Text("量 " + Format.volumeInLots(inspection.volume, market: chart.market))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .font(.system(size: 10, design: .monospaced))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 2)
        } else {
            HStack {
                Spacer()
                Text("长按图表查价")
                    .font(.system(size: 9))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
            .padding(.horizontal, 2)
        }
    }

    private static func timeLabel(_ time: Date, market: Market, multiDay: Bool) -> String {
        let formatter = DateFormatter.serverFormat(
            multiDay ? "MM-dd HH:mm" : "HH:mm",
            timeZone: market.exchangeTimeZone
        )
        return formatter.string(from: time)
    }

    /// Y 轴范围：以昨收为中心对称，保证昨收线在中间。
    private var priceRange: (min: Double, max: Double) {
        let prices = (points.map(\.price) + points.compactMap(\.avgPrice)).filter { $0 > 0 }
        let base = chart.prevClose
        guard base > 0, let maxPrice = prices.max(), let minPrice = prices.min() else {
            return (0, 1)
        }
        let spread = max(abs(maxPrice - base), abs(base - minPrice), base * 0.002)
        return (base - spread, base + spread)
    }

    // MARK: - 绘制

    private func draw(context: GraphicsContext, size: CGSize, priceHeight: CGFloat) {
        let width = size.width
        let range = priceRange
        let layout = chartLayout
        let days = layout.days
        let volumeTop = priceHeight + 14
        let volumeHeight = size.height - volumeTop

        func x(_ index: Int) -> CGFloat {
            let slot = index < layout.slots.count ? layout.slots[index] : index
            return width * CGFloat(slot) / CGFloat(max(layout.totalSlots - 1, 1))
        }
        func y(_ price: Double) -> CGFloat {
            let fraction = (price - range.min) / (range.max - range.min)
            return priceHeight * CGFloat(1 - fraction)
        }

        var grid = Path()
        grid.addRect(CGRect(x: 0, y: 0, width: width, height: priceHeight))
        context.stroke(grid, with: .color(.secondary.opacity(0.25)), lineWidth: 0.5)
        var midLine = Path()
        midLine.move(to: CGPoint(x: 0, y: priceHeight / 2))
        midLine.addLine(to: CGPoint(x: width, y: priceHeight / 2))
        context.stroke(midLine, with: .color(.secondary.opacity(0.4)),
                       style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))

        guard !points.isEmpty else {
            context.draw(Text("暂无分时数据").font(.caption).foregroundColor(.secondary),
                         at: CGPoint(x: width / 2, y: priceHeight / 2))
            return
        }

        var fill = Path()
        fill.move(to: CGPoint(x: x(0), y: priceHeight))
        for (index, point) in points.enumerated() {
            fill.addLine(to: CGPoint(x: x(index), y: y(point.price)))
        }
        fill.addLine(to: CGPoint(x: x(points.count - 1), y: priceHeight))
        fill.closeSubpath()
        let lastPrice = points.last!.price
        let trendColor: Color = lastPrice >= chart.prevClose ? UpDownColor.up : UpDownColor.down
        context.fill(fill, with: .linearGradient(
            Gradient(colors: [trendColor.opacity(0.18), trendColor.opacity(0.02)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: priceHeight)))

        var priceLine = Path()
        for (index, point) in points.enumerated() {
            let cgPoint = CGPoint(x: x(index), y: y(point.price))
            if index == 0 { priceLine.move(to: cgPoint) } else { priceLine.addLine(to: cgPoint) }
        }
        context.stroke(priceLine, with: .color(trendColor), lineWidth: 1.2)

        var avgLine = Path()
        var started = false
        for (index, point) in points.enumerated() {
            guard let avg = point.avgPrice else { continue }
            let cgPoint = CGPoint(x: x(index), y: y(avg))
            if started { avgLine.addLine(to: cgPoint) } else { avgLine.move(to: cgPoint); started = true }
        }
        context.stroke(avgLine, with: .color(.orange), lineWidth: 1)

        let market = chart.market
        let labelFont = Font.system(size: 9, design: .monospaced)
        context.draw(Text(Format.price(range.max, market: market)).font(labelFont).foregroundColor(UpDownColor.up),
                     at: CGPoint(x: 4, y: 7), anchor: .leading)
        context.draw(Text(Format.price(chart.prevClose, market: market)).font(labelFont).foregroundColor(.secondary),
                     at: CGPoint(x: 4, y: priceHeight / 2), anchor: .leading)
        context.draw(Text(Format.price(range.min, market: market)).font(labelFont).foregroundColor(UpDownColor.down),
                     at: CGPoint(x: 4, y: priceHeight - 7), anchor: .leading)
        if chart.prevClose > 0 {
            let maxPercent = (range.max - chart.prevClose) / chart.prevClose * 100
            context.draw(Text(String(format: "+%.2f%%", maxPercent)).font(labelFont).foregroundColor(UpDownColor.up),
                         at: CGPoint(x: width - 4, y: 7), anchor: .trailing)
            context.draw(Text(String(format: "-%.2f%%", maxPercent)).font(labelFont).foregroundColor(UpDownColor.down),
                         at: CGPoint(x: width - 4, y: priceHeight - 7), anchor: .trailing)
        }

        if days.count > 1 {
            for (offset, day) in days.enumerated() {
                let startX = x(day.startIndex)
                if offset > 0 {
                    var separator = Path()
                    separator.move(to: CGPoint(x: startX, y: 0))
                    separator.addLine(to: CGPoint(x: startX, y: priceHeight))
                    context.stroke(separator, with: .color(.secondary.opacity(0.3)),
                                   style: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                }
                context.draw(Text(day.label).font(labelFont).foregroundColor(.secondary),
                             at: CGPoint(x: startX + 2, y: priceHeight + 7), anchor: .leading)
            }
        } else {
            let sessions = market.tradingSessions
            if let first = sessions.first, let last = sessions.last {
                context.draw(Text(first.open).font(labelFont).foregroundColor(.secondary),
                             at: CGPoint(x: 2, y: priceHeight + 7), anchor: .leading)
                context.draw(Text(last.close).font(labelFont).foregroundColor(.secondary),
                             at: CGPoint(x: width - 2, y: priceHeight + 7), anchor: .trailing)
            }
        }

        let maxVolume = points.map(\.volume).max() ?? 0
        if maxVolume > 0, volumeHeight > 4 {
            let barWidth = max(width / CGFloat(layout.totalSlots) - 0.5, 0.5)
            var previousPrice = chart.prevClose
            for (index, point) in points.enumerated() {
                let barHeight = volumeHeight * CGFloat(point.volume / maxVolume)
                let color: Color = point.price >= previousPrice ? UpDownColor.up : UpDownColor.down
                let rect = CGRect(x: x(index) - barWidth / 2, y: size.height - barHeight,
                                  width: barWidth, height: barHeight)
                context.fill(Path(rect), with: .color(color.opacity(0.75)))
                previousPrice = point.price
            }
        }

        if let index = ChartSelection.clamped(selectedIndex, count: points.count),
           points.indices.contains(index) {
            let point = points[index]
            let crossX = x(index)
            let crossY = y(point.price)
            var cross = Path()
            cross.move(to: CGPoint(x: crossX, y: 0))
            cross.addLine(to: CGPoint(x: crossX, y: size.height))
            cross.move(to: CGPoint(x: 0, y: crossY))
            cross.addLine(to: CGPoint(x: width, y: crossY))
            context.stroke(cross, with: .color(.primary.opacity(0.6)),
                           style: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
            let dot = CGRect(x: crossX - 2.5, y: crossY - 2.5, width: 5, height: 5)
            context.fill(Path(ellipseIn: dot), with: .color(.primary))
            let priceText = Text(Format.price(point.price, market: market))
                .font(labelFont)
                .foregroundColor(.white)
            let resolved = context.resolve(priceText)
            let textSize = resolved.measure(in: CGSize(width: 100, height: 20))
            let bubble = CGRect(x: width - textSize.width - 8,
                                y: min(max(crossY - textSize.height / 2 - 2, 0), priceHeight - textSize.height - 4),
                                width: textSize.width + 6, height: textSize.height + 4)
            context.fill(Path(roundedRect: bubble, cornerRadius: 3),
                         with: .color(UpDownColor.comparing(point.price, to: chart.prevClose)))
            context.draw(resolved, at: CGPoint(x: bubble.midX, y: bubble.midY), anchor: .center)
        }
    }
}
