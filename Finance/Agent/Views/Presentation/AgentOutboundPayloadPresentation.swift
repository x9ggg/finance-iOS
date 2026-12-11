import Foundation

enum AgentOutboundPayloadPresentation {
    static func noSendReason(
        _ reason: AgentOutboundPayloadNoSendReason,
        locale: Locale = .current
    ) -> String {
        switch reason {
        case .insufficientSample:
            return AgentViewsSemanticLocalizer.localized(
                "本次不会发送模型请求 / 样本不足", locale: locale
            )
        case .technical(let failure):
            switch failure {
            case .network:
                return AgentViewsSemanticLocalizer.localized("网络请求未能完成", locale: locale)
            case .decode:
                return AgentViewsSemanticLocalizer.localized("刷新失败：响应无法解析", locale: locale)
            case .empty:
                return AgentViewsSemanticLocalizer.localized("没有可用 K 线", locale: locale)
            case .unsupported:
                return AgentViewsSemanticLocalizer.localized("当前数据源不支持所需日 K 数据", locale: locale)
            case .allSources, .unknown:
                return AgentViewsSemanticLocalizer.localized("加载失败", locale: locale)
            case .cancelled:
                return AgentViewsSemanticLocalizer.localized("分析已取消", locale: locale)
            }
        }
    }

    static func endpointFailure(
        _ failure: AgentOutboundPayloadEndpointFailure,
        locale: Locale = .current
    ) -> String {
        switch failure {
        case .missingHTTPSBase:
            return AgentViewsSemanticLocalizer.localized("请先填写 HTTPS 基址", locale: locale)
        case .invalidBaseURL:
            return AgentViewsSemanticLocalizer.localized("模型服务地址无效", locale: locale)
        }
    }
}
