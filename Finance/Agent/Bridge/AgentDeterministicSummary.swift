import Foundation
import SwiftUI

/// The compact, deterministic facts shown beside the analysis pipeline.
/// Values are derived from the immutable snapshot once; Views only format them.
struct AgentSummaryMetric: Equatable, Sendable, Identifiable {
    enum Kind: String, Sendable, Equatable {
        case currentPrice, ema20, atr14
        case rangeHigh, rangeLow, closePosition
        case rangeWidthAtr, distanceToHighAtr, distanceToLowAtr
    }

    let kind: Kind
    let label: String
    let value: Double?

    var id: Kind { kind }
}

struct AgentFeatureTag: Equatable, Sendable, Identifiable {
    let source: String
    let text: String

    var id: String { source + "\u{1e}" + text }
}

struct AgentDeterministicSummary: Equatable, Sendable {
    let metrics: [AgentSummaryMetric]
    let tags: [AgentFeatureTag]
    let features: SimpleMarketFeatures

    static func == (lhs: AgentDeterministicSummary, rhs: AgentDeterministicSummary) -> Bool {
        lhs.metrics == rhs.metrics && lhs.tags == rhs.tags
    }

    static func make(snapshot: AnalysisSnapshot) -> AgentDeterministicSummary {
        let frame = snapshot.asKlineFrame()
        let features = MarketFeatures.computeSimpleMarketFeatures(frame, lookback: 40)
        let current = frame.bars.first?.close
        let ema20 = frame.indicators.ema20.first.flatMap(finite)
        let atr14 = frame.indicators.atr14.first.flatMap(finite)
        let metrics: [AgentSummaryMetric] = [
            .init(kind: .currentPrice, label: "现价", value: finite(current)),
            .init(kind: .ema20, label: "EMA20", value: ema20),
            .init(kind: .atr14, label: "ATR14", value: atr14),
            .init(kind: .rangeHigh, label: "区间高", value: finite(features.rangeHigh)),
            .init(kind: .rangeLow, label: "区间低", value: finite(features.rangeLow)),
            .init(kind: .closePosition, label: "收盘分位", value: finite(features.pricePosition)),
            .init(kind: .rangeWidthAtr, label: "区间宽度 / ATR", value: finite(features.rangeWidthAtr)),
            .init(kind: .distanceToHighAtr, label: "距上沿 ATR", value: finite(features.distToHighAtr)),
            .init(kind: .distanceToLowAtr, label: "距下沿 ATR", value: finite(features.distToLowAtr)),
        ]
        return AgentDeterministicSummary(metrics: metrics, tags: makeTags(features), features: features)
    }

    private static func makeTags(_ f: SimpleMarketFeatures) -> [AgentFeatureTag] {
        var tags = [
            AgentFeatureTag(source: "zone", text: "区位：\(f.zone)"),
            AgentFeatureTag(source: "swing_structure", text: "波段：\(f.swingStructure)"),
            AgentFeatureTag(source: "hl_count", text: "H/L：多\(f.hlCount.bullCandidate.uppercased()) · 空\(f.hlCount.bearCandidate.uppercased())"),
            AgentFeatureTag(source: "barbwire", text: f.barbwireCandidate ? "铁丝网候选" : "非铁丝网候选"),
        ]
        if f.breakoutEvents.isEmpty {
            tags.append(AgentFeatureTag(source: "breakout_events", text: "近期突破事件：无"))
        } else {
            for event in f.breakoutEvents.prefix(4) {
                tags.append(AgentFeatureTag(
                    source: "breakout_events",
                    text: "近期\(eventLabel(event.event))：\(event.levelKind)"
                ))
            }
        }
        return tags
    }

    private static func eventLabel(_ event: String) -> String {
        switch event {
        case "breakout": return "突破"
        case "test": return "回测"
        case "failed": return "失败"
        default: return event
        }
    }

    private static func finite(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return value
    }
}

struct AgentDeterministicSummaryView: View {
    let summary: AgentDeterministicSummary
    let market: Market

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本地指标摘要")
                .font(DesignTypography.text(size: 13, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8), count: 3), spacing: 8) {
                ForEach(summary.metrics) { metric in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(metric.label)
                            .font(DesignTypography.text(size: 10, weight: .regular))
                            .foregroundStyle(DesignTokens.fg3)
                        Text(display(metric))
                            .font(DesignTypography.number(size: 12, weight: .medium))
                            .foregroundStyle(DesignTokens.fg)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(Text(metric.label))
                    .accessibilityValue(Text(display(metric)))
                    .accessibilityIdentifier("agent.summary.metric.\(metric.kind.rawValue)")
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(minimum: 0), spacing: 6), GridItem(.flexible(minimum: 0), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(Array(summary.tags.enumerated()), id: \.element.id) { index, tag in
                    Text(tag.text)
                        .font(DesignTypography.text(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.fg2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(DesignTokens.raised)
                        .clipShape(Capsule())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(Text(tag.text))
                        .accessibilityIdentifier("agent.summary.tag.\(tag.source).\(index)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("agent.summary.feature-tags")
        }
        .padding(12)
        .background(DesignTokens.panel)
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(DesignTokens.line2, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("本地指标摘要，9项指标，\(summary.tags.count)个特征标签"))
        .accessibilityIdentifier("agent.summary")
    }

    private func display(_ metric: AgentSummaryMetric) -> String {
        guard let value = metric.value else { return "不可用" }
        switch metric.kind {
        case .currentPrice, .ema20, .atr14, .rangeHigh, .rangeLow:
            return Format.price(value, market: market)
        case .closePosition:
            return Format.percent(value * 100)
        default:
            return Format.ratio(value)
        }
    }
}
