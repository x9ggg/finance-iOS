import SwiftUI

struct AgentDeterministicSummaryView: View {
    let summary: AgentDeterministicSummary
    let market: Market
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本地指标摘要").font(DesignTypography.text(.subheadline, weight: .semibold)).foregroundStyle(DesignTokens.fg)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8), count: 3), spacing: 8) {
                ForEach(summary.metrics) { metric in
                    VStack(alignment: .leading, spacing: 4) { Text(label(metric.kind)).font(DesignTypography.text(.caption, weight: .regular)).foregroundStyle(DesignTokens.fg3); Text(display(metric)).font(DesignTypography.number(.footnote, weight: .medium)).foregroundStyle(DesignTokens.fg).fixedSize(horizontal: false, vertical: true) }
                        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine).accessibilityLabel(Text(label(metric.kind))).accessibilityValue(Text(display(metric))).accessibilityIdentifier("agent.summary.metric.\(metric.kind.rawValue)")
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(minimum: 0), spacing: 6), GridItem(.flexible(minimum: 0), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(Array(summary.tags.enumerated()), id: \.element.id) { index, tag in
                    Text(tagLabel(tag)).font(DesignTypography.text(.caption2, weight: .medium)).foregroundStyle(tagColor(tag.semantic)).padding(.horizontal, 7).padding(.vertical, 5).background(DesignTokens.raised).clipShape(Capsule()).fixedSize(horizontal: false, vertical: true).accessibilityLabel(Text(tagLabel(tag))).accessibilityIdentifier("agent.summary.tag.\(stableTagKey(tag.kind)).\(index)")
                }
            }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .contain).accessibilityIdentifier("agent.summary.feature-tags")
        }.padding(12).background(DesignTokens.panel).overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(DesignTokens.line2, lineWidth: 1)).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).accessibilityElement(children: .contain).accessibilityLabel(Text("本地指标摘要，9项指标，\(summary.tags.count)个特征标签")).accessibilityIdentifier("agent.summary")
    }
    private func label(_ kind: AgentSummaryMetric.Kind) -> LocalizedStringKey { switch kind { case .currentPrice: return "现价"; case .ema20: return "EMA20"; case .atr14: return "ATR14"; case .rangeHigh: return "区间高"; case .rangeLow: return "区间低"; case .closePosition: return "收盘分位"; case .rangeWidthAtr: return "区间宽度 / ATR"; case .distanceToHighAtr: return "距上沿 ATR"; case .distanceToLowAtr: return "距下沿 ATR" } }
    private func stableTagKey(_ kind: AgentFeatureTag.Kind) -> String { switch kind { case .zone: return "zone"; case .swingStructure: return "swing_structure"; case .hlCount: return "hl_count"; case .barbwire: return "barbwire"; case .breakoutEvent: return "breakout_events" } }
    private func tagLabel(_ tag: AgentFeatureTag) -> LocalizedStringKey {
        switch tag.identity {
        case .zone(let value): return LocalizedStringKey(String(format: String(localized: "区位：%@"), zoneText(value)))
        case .swing(let value): return LocalizedStringKey(String(format: String(localized: "波段：%@"), swingText(value)))
        case .hl(let bull, let bear): return LocalizedStringKey(String(format: String(localized: "H/L：%@"), "\(bull)：\(bear)"))
        case .barbwire(let value): return value == .candidate ? "铁丝网候选" : "非铁丝网候选"
        case .breakout(let event, _): return event == .none ? "近期突破事件：无" : LocalizedStringKey(String(format: String(localized: "近期事件：%@"), eventText(event)))
        }
    }
    private func zoneText(_ value: AgentFeatureTag.Identity.Zone) -> String { switch value { case .upperThird: return String(localized: "上部"); case .middleThird: return String(localized: "中部"); case .lowerThird: return String(localized: "下部"); case .unknown: return String(localized: "未知") } }
    private func swingText(_ value: AgentFeatureTag.Identity.Swing) -> String { switch value { case .uptrend: return String(localized: "上升"); case .downtrend: return String(localized: "下降"); case .tradingRange: return String(localized: "区间"); case .unknown: return String(localized: "未知") } }
    private func eventText(_ value: AgentFeatureTag.Identity.Event) -> String { switch value { case .breakout: return String(localized: "突破"); case .test: return String(localized: "回测"); case .failed: return String(localized: "失败"); case .none: return String(localized: "无"); case .unknown: return String(localized: "未知") } }
    private func tagColor(_ semantic: AgentFeatureTag.Semantic) -> Color { switch semantic { case .bullish: return DesignTokens.gainLossColor(for: .green); case .bearish: return DesignTokens.gainLossColor(for: .red); case .neutral: return DesignTokens.fg2 } }
    private func display(_ metric: AgentSummaryMetric) -> String { guard let value = metric.value else { return String(localized: "不可用") }; switch metric.kind { case .currentPrice, .ema20, .atr14, .rangeHigh, .rangeLow: return Format.price(value, market: market); case .closePosition: return Format.percent(value * 100); default: return Format.ratio(value) } }
}
