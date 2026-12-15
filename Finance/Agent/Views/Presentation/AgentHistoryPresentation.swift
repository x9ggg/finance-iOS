import Foundation

enum AgentHistoryPresentation {
    static func stanceText(_ stance: DecisionStance?, locale: Locale = .current) -> String {
        guard let stance else { return "--" }
        switch stance {
        case .conservative: return AgentViewsSemanticLocalizer.localized("保守", locale: locale)
        case .balanced: return AgentViewsSemanticLocalizer.localized("均衡", locale: locale)
        case .aggressive: return AgentViewsSemanticLocalizer.localized("激进", locale: locale)
        case .extremeAggressive: return AgentViewsSemanticLocalizer.localized("极度激进", locale: locale)
        }
    }

    static func statusText(_ status: AnalysisRunTerminalStatus, locale: Locale = .current) -> String {
        switch status {
        case .succeeded: return AgentViewsSemanticLocalizer.localized("已完成", locale: locale)
        case .failed: return AgentViewsSemanticLocalizer.localized("失败", locale: locale)
        case .cancelled: return AgentViewsSemanticLocalizer.localized("已取消", locale: locale)
        }
    }

    static func planBadge(_ summary: AgentTracePlanSummary, locale: Locale = .current) -> String {
        switch summary {
        case .referencePlan(let plan):
            let direction = plan.direction == .long
                ? AgentViewsSemanticLocalizer.localized("做多", locale: locale)
                : AgentViewsSemanticLocalizer.localized("做空", locale: locale)
            let orderType = plan.orderType == .limit
                ? AgentViewsSemanticLocalizer.localized("限价单", locale: locale)
                : AgentViewsSemanticLocalizer.localized("突破单", locale: locale)
            return "\(direction) · \(orderType)"
        case .noPlan:
            return AgentViewsSemanticLocalizer.localized("无参考计划", locale: locale)
        case .incomplete:
            return AgentViewsSemanticLocalizer.localized("未完成", locale: locale)
        }
    }

    static func timestampText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    static func securityHeader(_ record: AgentTraceHistoryRecord, locale: Locale = .current) -> String {
        if let security = record.security {
            return "\(AgentViewsSemanticLocalizer.marketDisplayName(security.market, locale: locale)) · \(security.code)"
        }
        return record.symbolCode
    }
}
