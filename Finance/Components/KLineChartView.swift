import SwiftUI

/// K 线图（Canvas 自绘）：
/// 蜡烛图 + 单均线主图（MA5）+ 成交量副图；其余指标计算保留供领域契约使用。
/// + 长按十字线查价。指标算法见 Services/Indicators.swift。
struct KLineChartView: View {
    let bars: [KLineBar]
    let market: Market
    var mainIndicator: MainIndicator = .ma
    var subIndicator: SubIndicator = .volume

    @State private var selectedIndex: Int?

    private static let subHeightRatio: CGFloat = 0.26
    private static let maPeriods: [(period: Int, color: Color)] = [
        (5, .orange),
    ]

    init(bars: [KLineBar], market: Market, mainIndicator: MainIndicator = .ma, subIndicator: SubIndicator = .volume) {
        self.bars = ChartSeriesSanitizer.sanitizeBars(bars)
        self.market = market
        self.mainIndicator = mainIndicator
        self.subIndicator = subIndicator
    }

    var body: some View {
        VStack(spacing: 4) {
            legend
            GeometryReader { geo in
                Canvas { context, size in
                    draw(context: context, size: size)
                }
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
        .onChange(of: bars.count) { _, newCount in
            selectedIndex = ChartSelection.clamped(selectedIndex, count: newCount)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("K线图，共\(bars.count)根"))
        .accessibilityValue(Text(selectionAccessibilityValue))
        .accessibilityHint(Text("长按并拖动可查询任意K线"))
        .accessibilityIdentifier("detail.chart.kline")
    }

    private func updateSelection(atX x: CGFloat, width: CGFloat) {
        guard !bars.isEmpty, width > 0 else {
            selectedIndex = nil
            return
        }
        let raw = Int(x / width * CGFloat(bars.count))
        let index = ChartSelection.clamped(raw, count: bars.count)
        if selectedIndex != index { selectedIndex = index }
    }

    private var selectionAccessibilityValue: String {
        if let index = selectedIndex,
           let inspection = KLineInspection.make(bars: bars, index: index, market: market) {
            return inspection.accessibilitySummary
        }
        if let last = bars.last {
            return "最新收 \(Format.price(last.close, market: market))"
        }
        return "暂无K线数据"
    }

    // MARK: - 图例

    private var legend: some View {
        HStack(spacing: 8) {
            if let index = selectedIndex,
               let inspection = KLineInspection.make(bars: bars, index: index, market: market) {
                Group {
                    Text(Self.dateLabel(inspection.date, market: market))
                        .foregroundColor(.secondary)
                    Text("开 " + Format.price(inspection.open, market: market))
                    Text("高 " + Format.price(inspection.high, market: market))
                    Text("低 " + Format.price(inspection.low, market: market))
                    Text("收 " + Format.price(inspection.close, market: market))
                        .foregroundColor(UpDownColor.comparing(inspection.close, to: index > 0 ? bars[index - 1].close : inspection.open))
                    if let change = inspection.changePercent {
                        let reference = index > 0 ? bars[index - 1].close : inspection.open
                        Text(Format.percent(change))
                            .foregroundColor(UpDownColor.comparing(inspection.close, to: reference))
                    }
                    Text("量 " + Format.volumeInLots(inspection.volume, market: market))
                        .foregroundColor(.secondary)
                }
                Spacer()
            } else {
                switch mainIndicator {
                case .ma:
                    ForEach(Self.maPeriods, id: \.period) { item in
                        Text("MA\(item.period)").foregroundColor(item.color)
                    }
                case .boll:
                    Text("BOLL(20,2)").foregroundColor(.orange)
                case .none:
                    Text(" ")
                }
                Spacer()
                Text(subIndicator.rawValue).foregroundColor(.secondary)
            }
        }
        .font(.system(size: 10, design: .monospaced))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(height: 14)
        .padding(.horizontal, 2)
    }

    // MARK: - 绘制

    private func draw(context: GraphicsContext, size: CGSize) {
        guard !bars.isEmpty else {
            context.draw(Text("暂无K线数据").font(.caption).foregroundColor(.secondary),
                         at: CGPoint(x: size.width / 2, y: size.height / 2))
            return
        }
        let width = size.width
        let priceHeight = size.height * (1 - Self.subHeightRatio) - 16
        let subTop = priceHeight + 16
        let subHeight = size.height - subTop

        // 主图叠加指标线
        var overlays: [(values: [Double?], color: Color)] = []
        switch mainIndicator {
        case .ma:
            overlays = Self.maPeriods.map { (Indicators.ma(bars, period: $0.period), $0.color) }
        case .boll:
            let boll = Indicators.boll(bars)
            overlays = [(boll.mid, .orange), (boll.upper, .purple), (boll.lower, .purple)]
        case .none:
            overlays = []
        }

        let overlayValues = overlays.flatMap { $0.values.compactMap { $0 } }
        let allLows = bars.map { $0.low } + overlayValues
        let allHighs = bars.map { $0.high } + overlayValues
        guard var minPrice = allLows.min(), var maxPrice = allHighs.max() else { return }
        let padding = (maxPrice - minPrice) * 0.05 + 0.0001
        minPrice -= padding
        maxPrice += padding

        let slot = width / CGFloat(bars.count)
        let candleWidth = max(slot * 0.7, 1)

        func x(_ index: Int) -> CGFloat { slot * (CGFloat(index) + 0.5) }
        func y(_ price: Double) -> CGFloat {
            priceHeight * CGFloat(1 - (price - minPrice) / (maxPrice - minPrice))
        }

        // 边框
        context.stroke(Path(CGRect(x: 0, y: 0, width: width, height: priceHeight)),
                       with: .color(.secondary.opacity(0.25)), lineWidth: 0.5)

        // 蜡烛
        for (index, bar) in bars.enumerated() {
            let color: Color = bar.isUp ? UpDownColor.up : UpDownColor.down
            let centerX = x(index)
            var wick = Path()
            wick.move(to: CGPoint(x: centerX, y: y(bar.high)))
            wick.addLine(to: CGPoint(x: centerX, y: y(bar.low)))
            context.stroke(wick, with: .color(color), lineWidth: max(slot * 0.08, 0.5))

            let top = y(max(bar.open, bar.close))
            let bodyHeight = max(abs(y(bar.open) - y(bar.close)), 1)
            let body = CGRect(x: centerX - candleWidth / 2, y: top,
                              width: candleWidth, height: bodyHeight)
            if bar.isUp {
                // 阳线空心（沪深看盘习惯）
                context.stroke(Path(body), with: .color(color), lineWidth: 0.8)
            } else {
                context.fill(Path(body), with: .color(color))
            }
        }

        // 主图指标线
        for overlay in overlays {
            strokeLine(context: context, values: overlay.values, color: overlay.color,
                       x: x, y: y)
        }

        // 价格轴标签
        let labelFont = Font.system(size: 9, design: .monospaced)
        context.draw(Text(Format.price(maxPrice, market: market)).font(labelFont).foregroundColor(.secondary),
                     at: CGPoint(x: 4, y: 7), anchor: .leading)
        context.draw(Text(Format.price(minPrice, market: market)).font(labelFont).foregroundColor(.secondary),
                     at: CGPoint(x: 4, y: priceHeight - 7), anchor: .leading)

        // 首尾日期
        context.draw(Text(Self.dateLabel(bars[0].date, market: market)).font(labelFont).foregroundColor(.secondary),
                     at: CGPoint(x: 2, y: priceHeight + 8), anchor: .leading)
        context.draw(Text(Self.dateLabel(bars[bars.count - 1].date, market: market)).font(labelFont).foregroundColor(.secondary),
                     at: CGPoint(x: width - 2, y: priceHeight + 8), anchor: .trailing)

        // 副图
        drawSubChart(context: context, width: width, top: subTop, height: subHeight,
                     slot: slot, candleWidth: candleWidth, x: x)

        // 十字线（刷新缩减序列时夹紧选中索引，避免越界）
        if let index = ChartSelection.clamped(selectedIndex, count: bars.count),
           bars.indices.contains(index) {
            let bar = bars[index]
            var cross = Path()
            cross.move(to: CGPoint(x: x(index), y: 0))
            cross.addLine(to: CGPoint(x: x(index), y: size.height))
            cross.move(to: CGPoint(x: 0, y: y(bar.close)))
            cross.addLine(to: CGPoint(x: width, y: y(bar.close)))
            context.stroke(cross, with: .color(.primary.opacity(0.6)),
                           style: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
        }
    }

    /// 折线绘制工具
    private func strokeLine(context: GraphicsContext, values: [Double?], color: Color,
                            x: (Int) -> CGFloat, y: (Double) -> CGFloat) {
        var line = Path()
        var started = false
        for (index, value) in values.enumerated() {
            guard let value = value else { continue }
            let point = CGPoint(x: x(index), y: y(value))
            if started { line.addLine(to: point) } else { line.move(to: point); started = true }
        }
        context.stroke(line, with: .color(color), lineWidth: 0.8)
    }

    // MARK: - 副图

    private func drawSubChart(context: GraphicsContext, width: CGFloat, top: CGFloat,
                              height: CGFloat, slot: CGFloat, candleWidth: CGFloat,
                              x: (Int) -> CGFloat) {
        guard height > 8 else { return }
        switch subIndicator {
        case .volume:
            let maxVolume = bars.map { $0.volume }.max() ?? 0
            guard maxVolume > 0 else { return }
            for (index, bar) in bars.enumerated() {
                let barHeight = height * CGFloat(bar.volume / maxVolume)
                let color: Color = bar.isUp ? UpDownColor.up : UpDownColor.down
                let rect = CGRect(x: x(index) - candleWidth / 2, y: top + height - barHeight,
                                  width: candleWidth, height: barHeight)
                context.fill(Path(rect), with: .color(color.opacity(0.7)))
            }

        case .macd:
            let macd = Indicators.macd(bars)
            let all = macd.dif + macd.dea + macd.bar
            guard let maxValue = all.map({ abs($0) }).max(), maxValue > 0 else { return }
            func subY(_ value: Double) -> CGFloat {
                top + height / 2 * CGFloat(1 - value / maxValue)
            }
            // 零轴
            var zero = Path()
            zero.move(to: CGPoint(x: 0, y: subY(0)))
            zero.addLine(to: CGPoint(x: width, y: subY(0)))
            context.stroke(zero, with: .color(.secondary.opacity(0.3)), lineWidth: 0.5)
            // MACD 柱
            for (index, value) in macd.bar.enumerated() {
                let color: Color = value >= 0 ? UpDownColor.up : UpDownColor.down
                let rect = CGRect(x: x(index) - candleWidth / 4,
                                  y: min(subY(value), subY(0)),
                                  width: max(candleWidth / 2, 0.5),
                                  height: max(abs(subY(value) - subY(0)), 0.5))
                context.fill(Path(rect), with: .color(color.opacity(0.8)))
            }
            strokeLine(context: context, values: macd.dif.map { $0 }, color: .orange, x: x, y: subY)
            strokeLine(context: context, values: macd.dea.map { $0 }, color: .blue, x: x, y: subY)

        case .kdj:
            let kdj = Indicators.kdj(bars)
            let all = kdj.k + kdj.d + kdj.j
            guard let minValue = all.min(), let maxValue = all.max(), maxValue > minValue else { return }
            func subY(_ value: Double) -> CGFloat {
                top + height * CGFloat(1 - (value - minValue) / (maxValue - minValue))
            }
            strokeLine(context: context, values: kdj.k.map { $0 }, color: .orange, x: x, y: subY)
            strokeLine(context: context, values: kdj.d.map { $0 }, color: .blue, x: x, y: subY)
            strokeLine(context: context, values: kdj.j.map { $0 }, color: .purple, x: x, y: subY)

        case .rsi:
            let rsiSeries: [(period: Int, color: Color)] = [(6, .orange), (12, .blue), (24, .purple)]
            let allValues = rsiSeries.flatMap { Indicators.rsi(bars, period: $0.period).compactMap { $0 } }
            guard let minValue = allValues.min(), let maxValue = allValues.max(), maxValue > minValue else { return }
            func subY(_ value: Double) -> CGFloat {
                top + height * CGFloat(1 - (value - minValue) / (maxValue - minValue))
            }
            for series in rsiSeries {
                strokeLine(context: context, values: Indicators.rsi(bars, period: series.period),
                           color: series.color, x: x, y: subY)
            }
        }
    }

    private static func dateLabel(_ date: Date, market: Market) -> String {
        let formatter = DateFormatter.serverFormat("yy/MM/dd", timeZone: market.exchangeTimeZone)
        return formatter.string(from: date)
    }
}
