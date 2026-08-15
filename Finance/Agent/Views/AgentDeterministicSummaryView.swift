import SwiftUI

struct AgentDeterministicSummaryView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let summary: AgentDeterministicSummary
    let market: Market

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本地指标摘要")
                .font(DesignTypography.text(.subheadline, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)

            LazyVGrid(columns: metricColumns, spacing: 8) {
                ForEach(summary.metrics) { metric in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(metricLabel(metric.kind))
                            .font(DesignTypography.text(.caption, weight: .regular))
                            .foregroundStyle(DesignTokens.fg3)
                        Text(verbatim: metricDisplay(metric))
                            .font(DesignTypography.number(.footnote, weight: .medium))
                            .foregroundStyle(DesignTokens.fg)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(Text(metricLabel(metric.kind)))
                    .accessibilityValue(Text(verbatim: metricDisplay(metric)))
                    .accessibilityIdentifier("agent.summary.metric.\(metric.kind.rawValue)")
                }
            }

            LazyVGrid(columns: tagColumns, alignment: .leading, spacing: 6) {
                ForEach(Array(summary.tags.enumerated()), id: \.element.id) { index, tag in
                    tagText(tag)
                        .font(DesignTypography.text(.caption2, weight: .medium))
                        .foregroundStyle(tagColor(tag.semantic))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DesignTokens.raised)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(Text(verbatim: tagAccessibilityLabel(tag)))
                        .accessibilityIdentifier("agent.summary.tag.\(stableTagKey(tag.kind)).\(index)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("agent.summary.feature-tags")
        }
        .padding(12)
        .background(DesignTokens.panel)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(DesignTokens.line2, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            Text("本地指标摘要")
            + Text(verbatim: ", ")
            + Text("九项指标")
            + Text(verbatim: ", ")
            + Text(String(format: String(localized: "%lld 个特征标签"), Int64(summary.tags.count)))
        )
        .accessibilityIdentifier("agent.summary")
    }

    private var metricColumns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(minimum: 0), spacing: 8),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 3
        )
    }

    private var tagColumns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(minimum: 0), spacing: 6),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
        )
    }

    private func metricLabel(_ kind: AgentSummaryMetric.Kind) -> LocalizedStringKey {
        switch kind {
        case .currentPrice: return "现价"
        case .ema20: return "EMA20"
        case .atr14: return "ATR14"
        case .rangeHigh: return "区间高"
        case .rangeLow: return "区间低"
        case .closePosition: return "收盘分位"
        case .rangeWidthAtr: return "区间宽度 / ATR"
        case .distanceToHighAtr: return "距上沿 ATR"
        case .distanceToLowAtr: return "距下沿 ATR"
        }
    }

    private func stableTagKey(_ kind: AgentFeatureTag.Kind) -> String {
        switch kind {
        case .zone: return "zone"
        case .swingStructure: return "swing_structure"
        case .hlCount: return "hl_count"
        case .barbwire: return "barbwire"
        case .breakoutEvent: return "breakout_events"
        }
    }

    @ViewBuilder
    private func tagText(_ tag: AgentFeatureTag) -> some View {
        switch tag.identity {
        case .zone(let value):
            Text("区位") + separator + zoneText(value)
        case .swing(let value):
            Text("波段结构") + separator + swingText(value)
        case .hl(let high, let low):
            Text("H/L 计数") + separator
                + Text("多头候选") + Text(verbatim: " ") + highText(high)
                + Text(verbatim: ", ")
                + Text("空头候选") + Text(verbatim: " ") + lowText(low)
        case .barbwire(let value):
            value == .candidate ? Text("铁丝网候选") : Text("非铁丝网候选")
        case .breakout(let event, let level):
            Text("突破事件") + separator + eventText(event) + breakoutLevelSuffix(level)
        }
    }

    private var separator: Text { Text(verbatim: " · ") }

    private func zoneText(_ value: AgentFeatureTag.Identity.Zone) -> Text {
        switch value {
        case .upperThird: return Text("上部")
        case .middleThird: return Text("中部")
        case .lowerThird: return Text("下部")
        case .unknown: return Text("未知")
        }
    }

    private func swingText(_ value: AgentFeatureTag.Identity.Swing) -> Text {
        switch value {
        case .higherHighHigherLow: return Text("更高高点与更高低点")
        case .lowerLowLowerHigh: return Text("更低低点与更低高点")
        case .mixed: return Text("混合结构")
        case .insufficient: return Text("样本不足")
        case .unknown: return Text("未知")
        }
    }

    private func highText(_ value: AgentFeatureTag.Identity.HighCount) -> Text {
        switch value {
        case .none: return Text("无")
        case .h1: return Text(verbatim: "H1")
        case .h2: return Text(verbatim: "H2")
        case .h3: return Text(verbatim: "H3")
        case .unknown: return Text("未知")
        }
    }

    private func lowText(_ value: AgentFeatureTag.Identity.LowCount) -> Text {
        switch value {
        case .none: return Text("无")
        case .l1: return Text(verbatim: "L1")
        case .l2: return Text(verbatim: "L2")
        case .l3: return Text(verbatim: "L3")
        case .unknown: return Text("未知")
        }
    }

    private func eventText(_ value: AgentFeatureTag.Identity.Event) -> Text {
        switch value {
        case .breakout: return Text("突破")
        case .test: return Text("回测")
        case .failed: return Text("突破失败")
        case .none: return Text("无")
        case .unknown: return Text("未知")
        }
    }

    private func breakoutLevelSuffix(_ value: AgentFeatureTag.Identity.BreakoutLevel?) -> Text {
        guard let value else { return Text(verbatim: "") }
        switch value {
        case .rangeHigh: return separator + Text("区间上沿")
        case .rangeLow: return separator + Text("区间下沿")
        case .unknown: return separator + Text("未知价位")
        }
    }

    private func tagAccessibilityLabel(_ tag: AgentFeatureTag) -> String {
        switch tag.identity {
        case .zone(let value):
            return join(String(localized: "区位"), localizedZone(value))
        case .swing(let value):
            return join(String(localized: "波段结构"), localizedSwing(value))
        case .hl(let high, let low):
            return Self.hlAccessibilityLabel(high: high, low: low)
        case .barbwire(let value):
            return value == .candidate ? String(localized: "铁丝网候选") : String(localized: "非铁丝网候选")
        case .breakout(let event, let level):
            return [String(localized: "突破事件"), localizedEvent(event), localizedLevel(level)]
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
        }
    }

    static func localizedHigh(_ value: AgentFeatureTag.Identity.HighCount) -> String {
        switch value {
        case .none: return String(localized: "无")
        case .h1: return String(localized: "H1")
        case .h2: return String(localized: "H2")
        case .h3: return String(localized: "H3")
        case .unknown: return String(localized: "未知")
        }
    }

    static func localizedLow(_ value: AgentFeatureTag.Identity.LowCount) -> String {
        switch value {
        case .none: return String(localized: "无")
        case .l1: return String(localized: "L1")
        case .l2: return String(localized: "L2")
        case .l3: return String(localized: "L3")
        case .unknown: return String(localized: "未知")
        }
    }

    static func hlAccessibilityLabel(
        high: AgentFeatureTag.Identity.HighCount,
        low: AgentFeatureTag.Identity.LowCount
    ) -> String {
        [
            String(localized: "H/L 计数"),
            "\(String(localized: "多头候选")) \(localizedHigh(high))",
            "\(String(localized: "空头候选")) \(localizedLow(low))",
        ].joined(separator: ", ")
    }

    private func localizedZone(_ value: AgentFeatureTag.Identity.Zone) -> String {
        switch value {
        case .upperThird: return String(localized: "上部")
        case .middleThird: return String(localized: "中部")
        case .lowerThird: return String(localized: "下部")
        case .unknown: return String(localized: "未知")
        }
    }

    private func localizedSwing(_ value: AgentFeatureTag.Identity.Swing) -> String {
        switch value {
        case .higherHighHigherLow: return String(localized: "更高高点与更高低点")
        case .lowerLowLowerHigh: return String(localized: "更低低点与更低高点")
        case .mixed: return String(localized: "混合结构")
        case .insufficient: return String(localized: "样本不足")
        case .unknown: return String(localized: "未知")
        }
    }

    private func localizedEvent(_ value: AgentFeatureTag.Identity.Event) -> String {
        switch value {
        case .breakout: return String(localized: "突破")
        case .test: return String(localized: "回测")
        case .failed: return String(localized: "突破失败")
        case .none: return String(localized: "无")
        case .unknown: return String(localized: "未知")
        }
    }

    private func localizedLevel(_ value: AgentFeatureTag.Identity.BreakoutLevel?) -> String {
        guard let value else { return "" }
        switch value {
        case .rangeHigh: return String(localized: "区间上沿")
        case .rangeLow: return String(localized: "区间下沿")
        case .unknown: return String(localized: "未知价位")
        }
    }

    private func join(_ lhs: String, _ rhs: String) -> String { "\(lhs), \(rhs)" }

    private func tagColor(_ semantic: AgentFeatureTag.Semantic) -> Color {
        switch AgentFeatureTagPresentation.colorRole(for: semantic) {
        case .gain: return DesignTokens.gainLossColor(for: .green)
        case .loss: return DesignTokens.gainLossColor(for: .red)
        case .neutral: return DesignTokens.fg2
        }
    }

    private func metricDisplay(_ metric: AgentSummaryMetric) -> String {
        guard let value = metric.value else { return String(localized: "不可用") }
        switch metric.kind {
        case .currentPrice, .ema20, .atr14, .rangeHigh, .rangeLow:
            return Format.price(value, market: market)
        case .closePosition:
            return Format.percent(value * 100)
        case .rangeWidthAtr, .distanceToHighAtr, .distanceToLowAtr:
            return Format.ratio(value)
        }
    }
}

enum AgentFeatureTagColorRole: String, Sendable, Equatable {
    case gain
    case loss
    case neutral
}

enum AgentFeatureTagPresentation {
    static func colorRole(for semantic: AgentFeatureTag.Semantic) -> AgentFeatureTagColorRole {
        switch semantic {
        case .bullish: return .gain
        case .bearish: return .loss
        case .neutral: return .neutral
        }
    }
}
