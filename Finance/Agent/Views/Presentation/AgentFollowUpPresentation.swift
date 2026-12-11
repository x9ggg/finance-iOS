import Foundation

enum AgentFollowUpPresentation {
    static func text(_ suggestion: AgentFollowUpSuggestion) -> String {
        text(suggestion, locale: .current)
    }

    static func text(_ suggestion: AgentFollowUpSuggestion, locale: Locale) -> String {
        switch suggestion {
        case .direction:
            return AgentViewsSemanticLocalizer.localized("程序投票的方向依据是什么？", locale: locale)
        case .invalidation:
            return AgentViewsSemanticLocalizer.localized("结构失效位在哪，破了意味着什么？", locale: locale)
        case .peers:
            return AgentViewsSemanticLocalizer.localized("和同业比，这只股票算强还是弱？", locale: locale)
        case .geometry:
            return AgentViewsSemanticLocalizer.localized("最近几根 K 线的逐棒几何怎么读？", locale: locale)
        }
    }

    static func crossSectionNotice(locale: Locale = .current) -> String {
        AgentViewsSemanticLocalizer.localized("本次分析未纳入板块横截面数据。", locale: locale)
    }

    static var crossSectionNotice: String {
        crossSectionNotice(locale: .current)
    }

    static func matchingSuggestion(_ text: String, locale: Locale = .current) -> AgentFollowUpSuggestion? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return AgentFollowUpSuggestion.allCases.first { self.text($0, locale: locale) == trimmed }
    }
}

enum AgentMessageAccessibility {
    static func user(_ message: String, locale: Locale = .current) -> String {
        String(format: AgentViewsSemanticLocalizer.localized("用户消息：%@", locale: locale), locale: locale, message)
    }

    static func assistant(_ message: String, locale: Locale = .current) -> String {
        guard !message.isEmpty else { return AgentViewsSemanticLocalizer.localized("AI 正在回复", locale: locale) }
        return String(format: AgentViewsSemanticLocalizer.localized("AI 回复：%@", locale: locale), locale: locale, message)
    }

    static func retry(turnID: String, locale: Locale = .current) -> String {
        String(format: AgentViewsSemanticLocalizer.localized("重试追问 %@", locale: locale), locale: locale, turnID)
    }
}

enum AgentFollowUpFailurePresentation {
    static func reason(_ failure: AgentFollowUpFailure, locale: Locale = .current) -> String {
        switch failure.reason {
        case .networkUnavailable: return AgentViewsSemanticLocalizer.localized("追问请求未能完成", locale: locale)
        case .requestTimedOut: return AgentViewsSemanticLocalizer.localized("追问请求已超时", locale: locale)
        case .authenticationRejected: return AgentViewsSemanticLocalizer.localized("追问服务拒绝了认证", locale: locale)
        case .invalidConfiguration: return AgentViewsSemanticLocalizer.localized("模型服务配置需要修复", locale: locale)
        case .contractExhausted: return AgentViewsSemanticLocalizer.localized("追问服务输出无法解析", locale: locale)
        case .quotaExhausted: return AgentViewsSemanticLocalizer.localized("模型服务额度已耗尽", locale: locale)
        case .tokenBudgetExhausted: return AgentViewsSemanticLocalizer.localized("本次追问的 token 预算不足", locale: locale)
        case .unexpected:
            switch failure.cause {
            case .modelHTTP(let status):
                let base = AgentViewsSemanticLocalizer.localized(
                    "追问服务返回了无法恢复的错误",
                    locale: locale
                )
                return "\(base) · HTTP \(status)"
            case .repositoryLoad:
                return AgentViewsSemanticLocalizer.localized("加载失败", locale: locale)
            case .repositoryDecode, .repositoryHTTP(_), .repositoryAllSources,
                 .providerFailure, .providerTransport, .modelContractOutput, .none:
                return AgentViewsSemanticLocalizer.localized("追问服务返回了无法恢复的错误", locale: locale)
            }
        }
    }

    static func nextStep(_ failure: AgentFollowUpFailure, locale: Locale = .current) -> String {
        switch failure.recovery {
        case .retry: return AgentViewsSemanticLocalizer.localized("请检查网络后重试追问；已发送的问题会保留。", locale: locale)
        case .settings: return AgentViewsSemanticLocalizer.localized("请前往设置检查服务地址、API Key 或额度。", locale: locale)
        case .none: return AgentViewsSemanticLocalizer.localized("请稍后重新提问。", locale: locale)
        }
    }
}
