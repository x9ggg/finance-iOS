import SwiftUI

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
}
