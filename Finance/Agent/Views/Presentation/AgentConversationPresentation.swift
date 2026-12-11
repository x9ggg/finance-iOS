import SwiftUI

enum AgentDataQualityPresentation {
    static func issue(_ code: DataQualityIssueCode, locale: Locale = .current) -> String {
        switch code {
        case .emptyBars: return AgentViewsSemanticLocalizer.localized("未取得 K 线", locale: locale)
        case .insufficientClosedBars: return AgentViewsSemanticLocalizer.localized("已收盘 K 线少于目标数量", locale: locale)
        case .outOfOrderTimestamps: return AgentViewsSemanticLocalizer.localized("K 线时间顺序异常", locale: locale)
        case .duplicateTimestamps: return AgentViewsSemanticLocalizer.localized("K 线包含重复时间", locale: locale)
        case .nonFiniteOHLC: return AgentViewsSemanticLocalizer.localized("K 线包含无效价格", locale: locale)
        case .invalidOHLCConsistency: return AgentViewsSemanticLocalizer.localized("K 线高低价关系异常", locale: locale)
        case .staleData: return AgentViewsSemanticLocalizer.localized("最新 K 线可能陈旧", locale: locale)
        case .unknownCalendarCannotAssertFreshness: return AgentViewsSemanticLocalizer.localized("交易日历不足以确认新鲜度", locale: locale)
        case .continuityGap: return AgentViewsSemanticLocalizer.localized("K 线序列存在连续性缺口", locale: locale)
        case .formingBarInSnapshot: return AgentViewsSemanticLocalizer.localized("已排除尚未收盘的 K 线", locale: locale)
        }
    }

    static func continuation(closedBarCount: Int, locale: Locale = .current) -> String {
        String(
            format: AgentViewsSemanticLocalizer.localized("已基于 %lld 根现有已收盘日 K 继续分析", locale: locale), locale: locale,
            Int64(closedBarCount)
        )
    }

    static func accessibilityLabel(_ diagnostics: AgentKlineQualityDiagnostics, locale: Locale = .current) -> String {
        let details = diagnostics.issueCodes.map { issue($0, locale: locale) }
            .joined(separator: AgentViewsSemanticLocalizer.localized("；", locale: locale))
        return String(
            format: AgentViewsSemanticLocalizer.localized("数据质量诊断：%@。%@", locale: locale), locale: locale,
            details, continuation(closedBarCount: diagnostics.closedBarCount, locale: locale)
        )
    }
}

enum AgentStage1DiagnosisPresentation {
    static func cycle(_ identity: AgentStage1CyclePosition, locale: Locale = .current) -> String {
        switch identity {
        case .spike: return AgentViewsSemanticLocalizer.localized("尖峰", locale: locale)
        case .microChannel: return AgentViewsSemanticLocalizer.localized("微型通道", locale: locale)
        case .tightChannel: return AgentViewsSemanticLocalizer.localized("窄通道", locale: locale)
        case .normalChannel: return AgentViewsSemanticLocalizer.localized("正常通道", locale: locale)
        case .broadChannel: return AgentViewsSemanticLocalizer.localized("宽通道", locale: locale)
        case .trendingTradingRange: return AgentViewsSemanticLocalizer.localized("趋势型震荡", locale: locale)
        case .tradingRange: return AgentViewsSemanticLocalizer.localized("震荡区间", locale: locale)
        case .extremeTradingRange: return AgentViewsSemanticLocalizer.localized("极端震荡", locale: locale)
        case .unknown: return AgentViewsSemanticLocalizer.localized("未知", locale: locale)
        }
    }

    static func direction(_ identity: AgentStage1Direction, locale: Locale = .current) -> String {
        switch identity {
        case .bullish: return AgentViewsSemanticLocalizer.localized("多头", locale: locale)
        case .bearish: return AgentViewsSemanticLocalizer.localized("空头", locale: locale)
        case .neutral: return AgentViewsSemanticLocalizer.localized("中性", locale: locale)
        case .unknown: return AgentViewsSemanticLocalizer.localized("未知", locale: locale)
        }
    }

    static func phase(_ identity: AgentStage1MarketPhase, locale: Locale = .current) -> String {
        switch identity {
        case .stable: return AgentViewsSemanticLocalizer.localized("稳定", locale: locale)
        case .transitioning: return AgentViewsSemanticLocalizer.localized("转换中", locale: locale)
        case .trending: return AgentViewsSemanticLocalizer.localized("趋势中", locale: locale)
        case .unknown: return AgentViewsSemanticLocalizer.localized("未知", locale: locale)
        }
    }

    static func directionValue(_ identity: AgentStage1Direction) -> Double? {
        switch identity {
        case .bullish: return 1
        case .bearish: return -1
        case .neutral, .unknown: return nil
        }
    }

    static func directionColor(_ identity: AgentStage1Direction) -> Color {
        UpDownColor.for_(directionValue(identity))
    }

    static func accessibilityLabel(_ model: AgentStage1DiagnosisModel, locale: Locale = .current) -> String {
        var parts = [
            AgentViewsSemanticLocalizer.localized("阶段一诊断结果", locale: locale),
            AgentViewsSemanticLocalizer.localized("周期", locale: locale) + " " + cycle(model.cyclePosition, locale: locale),
            AgentViewsSemanticLocalizer.localized("方向", locale: locale) + " " + direction(model.direction, locale: locale),
        ]
        if let phase = model.marketPhase {
            parts.append(AgentViewsSemanticLocalizer.localized("阶段", locale: locale) + " " + self.phase(phase, locale: locale))
        }
        return parts.joined(separator: AgentViewsSemanticLocalizer.localized("，", locale: locale))
    }
}
