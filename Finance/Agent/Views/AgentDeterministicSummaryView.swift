import SwiftUI

struct AgentDeterministicSummaryView: View {
    @Environment(\.locale) private var locale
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
                        Text(verbatim: metricDisplay(metric, locale: locale))
                            .font(DesignTypography.number(.footnote, weight: .medium))
                            .foregroundStyle(DesignTokens.fg)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(Text(metricLabel(metric.kind)))
                    .accessibilityValue(Text(verbatim: metricDisplay(metric, locale: locale)))
                    .accessibilityIdentifier("agent.summary.metric.\(metric.kind.rawValue)")
                }
            }

            LazyVGrid(columns: tagColumns, alignment: .leading, spacing: 6) {
                ForEach(Array(summary.tags.enumerated()), id: \.element.id) { index, tag in
                    let localizedTag = tagAccessibilityLabel(tag, locale: locale)
                    Text(verbatim: localizedTag)
                        .font(DesignTypography.text(.caption2, weight: .medium))
                        .foregroundStyle(AgentFeatureTagPresentation.color(for: tag.semantic))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DesignTokens.raised)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(Text(verbatim: localizedTag))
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
            + Text(verbatim: String(format: AgentViewsSemanticLocalizer.localized("%lld 个特征标签", locale: locale), locale: locale, Int64(summary.tags.count)))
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

    private func tagAccessibilityLabel(_ tag: AgentFeatureTag, locale: Locale = .current) -> String {
        switch tag.identity {
        case .zone(let value):
            return join(
                AgentViewsSemanticLocalizer.localized("区位", locale: locale),
                AgentViewsSemanticLocalizer.zone(value.rawValue, locale: locale),
                locale: locale
            )
        case .swing(let value):
            return join(
                AgentViewsSemanticLocalizer.localized("波段结构", locale: locale),
                localizedSwing(value, locale: locale),
                locale: locale
            )
        case .hl(let high, let low):
            return Self.hlAccessibilityLabel(high: high, low: low, locale: locale)
        case .barbwire(let value):
            return value == .candidate
                ? AgentViewsSemanticLocalizer.localized("铁丝网候选", locale: locale)
                : AgentViewsSemanticLocalizer.localized("非铁丝网候选", locale: locale)
        case .breakout(let event, let level):
            return [
                AgentViewsSemanticLocalizer.localized("突破事件", locale: locale),
                AgentViewsSemanticLocalizer.event(event.rawValue, locale: locale),
                AgentViewsSemanticLocalizer.level(level?.rawValue, locale: locale)
            ]
                .filter { !$0.isEmpty }
                .joined(separator: AgentViewsSemanticLocalizer.localized(", ", locale: locale))
        }
    }

    static func localizedHigh(_ value: AgentFeatureTag.Identity.HighCount, locale: Locale = .current) -> String {
        switch value {
        case .none: return AgentViewsSemanticLocalizer.localized("无", locale: locale)
        case .h1: return "H1"
        case .h2: return "H2"
        case .h3: return "H3"
        case .unknown: return AgentViewsSemanticLocalizer.localized("未知", locale: locale)
        }
    }

    static func localizedLow(_ value: AgentFeatureTag.Identity.LowCount, locale: Locale = .current) -> String {
        switch value {
        case .none: return AgentViewsSemanticLocalizer.localized("无", locale: locale)
        case .l1: return "L1"
        case .l2: return "L2"
        case .l3: return "L3"
        case .unknown: return AgentViewsSemanticLocalizer.localized("未知", locale: locale)
        }
    }

    static func hlAccessibilityLabel(
        high: AgentFeatureTag.Identity.HighCount,
        low: AgentFeatureTag.Identity.LowCount,
        locale: Locale = .current
    ) -> String {
        [
            AgentViewsSemanticLocalizer.localized("H/L 计数", locale: locale),
            "\(AgentViewsSemanticLocalizer.localized("多头候选", locale: locale)) \(localizedHigh(high, locale: locale))",
            "\(AgentViewsSemanticLocalizer.localized("空头候选", locale: locale)) \(localizedLow(low, locale: locale))",
        ].joined(separator: AgentViewsSemanticLocalizer.localized(", ", locale: locale))
    }

    private func localizedSwing(_ value: AgentFeatureTag.Identity.Swing, locale: Locale = .current) -> String {
        switch value {
        case .higherHighHigherLow: return AgentViewsSemanticLocalizer.localized("更高高点与更高低点", locale: locale)
        case .lowerLowLowerHigh: return AgentViewsSemanticLocalizer.localized("更低低点与更低高点", locale: locale)
        case .mixed: return AgentViewsSemanticLocalizer.localized("混合结构", locale: locale)
        case .insufficient: return AgentViewsSemanticLocalizer.localized("样本不足", locale: locale)
        case .unknown: return AgentViewsSemanticLocalizer.localized("未知", locale: locale)
        }
    }

    private func join(_ lhs: String, _ rhs: String, locale: Locale) -> String {
        "\(lhs)\(AgentViewsSemanticLocalizer.localized(", ", locale: locale))\(rhs)"
    }

    private func metricDisplay(_ metric: AgentSummaryMetric, locale: Locale = .current) -> String {
        guard let value = metric.value else { return AgentViewsSemanticLocalizer.localized("不可用", locale: locale) }
        switch metric.kind {
        case .currentPrice, .ema20, .atr14, .rangeHigh, .rangeLow:
            return String(format: "%" + "." + String(market.priceDecimals) + "f", locale: locale, value)
        case .closePosition:
            return String(format: "%+.2f%%", locale: locale, value * 100)
        case .rangeWidthAtr, .distanceToHighAtr, .distanceToLowAtr:
            return String(format: "%.2f", locale: locale, value)
        }
    }
}

enum AgentFeatureTagColorRole: String, Sendable, Equatable {
    case gain
    case loss
    case neutral
}

enum AgentFeatureTagPresentation {
    static func directionValue(for semantic: AgentFeatureTag.Semantic) -> Double? {
        switch semantic {
        case .bullish: return 1
        case .bearish: return -1
        case .neutral: return nil
        }
    }

    static func colorRole(for semantic: AgentFeatureTag.Semantic) -> AgentFeatureTagColorRole {
        switch semantic {
        case .bullish: return .gain
        case .bearish: return .loss
        case .neutral: return .neutral
        }
    }

    static func configuredColorRole(
        for semantic: AgentFeatureTag.Semantic,
        convention: GainLossConvention
    ) -> GainLossColorRole {
        convention.role(for: directionValue(for: semantic))
    }

    static func color(for semantic: AgentFeatureTag.Semantic) -> Color {
        UpDownColor.for_(directionValue(for: semantic))
    }
}
