import Foundation

#if DEBUG
enum AgentUITestFixtures {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["UITEST_AGENT_FIXTURES"] == "1"
    }

    static func isDataQualityNoPlanSecurity(_ security: SecurityID) -> Bool {
        security.market == .sz && security.code == "000002"
    }

    static func isPartialLocalOnlySecurity(_ security: SecurityID) -> Bool {
        security.market == .sz && security.code == "000019"
    }

    static func qualityOutcome(for security: SecurityID, now: Date = Date()) -> RepositoryKlineQualityOutcome? {
        guard case .success(let facts) = RepositoryKlineQualityPipeline.makeFetchFacts(
            security: security,
            dataSourceKind: .automatic,
            repositoryName: "uitest-agent-fixture",
            repositoryCacheIdentity: "uitest-agent-fixture"
        ) else {
            return nil
        }
        if isDataQualityNoPlanSecurity(security) {
            return RepositoryKlineQualityPipeline.evaluate(
                bars: [],
                security: security,
                fetch: facts,
                now: now
            )
        }
        let requestedCount = isPartialLocalOnlySecurity(security) ? 12 : RepositoryKlineMapping.requiredClosedBarCount
        guard let window = closedRepositoryWindow(
            for: security,
            now: now,
            count: requestedCount
        ) else { return nil }
        let outcome = RepositoryKlineQualityPipeline.evaluate(
            bars: window.bars,
            security: security,
            fetch: facts,
            now: window.now
        )
        guard case .eligible = outcome else { return nil }
        return outcome
    }

    static func makeReplayClient(for security: SecurityID = SecurityID(market: .sz, code: "000001")) -> AgentReplayStreamingClient {
        let hold = holdDelayNanoseconds
        switch (security.market, security.code) {
        case (.sz, "000858"):
            return AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(content: waitStage1JSON, delayNanoseconds: hold),
            ])
        case (.sh, "600519"):
            return AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(content: validStage1JSON, delayNanoseconds: hold),
                AgentScriptedLLMReply(content: safetyVetoStage2JSON),
            ])
        default:
            return AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(content: validStage1JSON, delayNanoseconds: hold),
                AgentScriptedLLMReply(content: validStage2JSON, chunks: tokenChunks(validStage2JSON)),
            ])
        }
    }

    static func makeFollowUpReplayClient(for security: SecurityID) -> AgentReplayStreamingClient {
        switch ProcessInfo.processInfo.environment["UITEST_AGENT_FOLLOWUP_FAILURE"] {
        case "network":
            return AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(error: .transport("fixture offline")),
                AgentScriptedLLMReply(content: "夹具回复：网络恢复后追问成功。"),
            ])
        case "authentication":
            return AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(error: .http(status: 401, body: "fixture invalid key")),
            ])
        case "unrecoverable":
            return AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(error: .trackingTokenBudgetInsufficient("fixture budget")),
            ])
        default:
            break
        }
        return AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(
                content: "夹具回复：方向依据来自均线斜率与通道结构。",
                chunks: ["夹具回复：方向依据来自均线斜率", "与通道结构。"],
                delayNanoseconds: 3_000_000_000,
                chunkDelayNanoseconds: 3_000_000_000
            ),
            AgentScriptedLLMReply(
                content: "夹具回复：结构仍在有效范围内，请等待确认。",
                chunks: ["夹具回复：结构仍在有效范围内", "，请等待确认。"],
                delayNanoseconds: 3_000_000_000,
                chunkDelayNanoseconds: 3_000_000_000
            ),
        ])
    }

    private static var holdDelayNanoseconds: UInt64 {
        ProcessInfo.processInfo.environment["UITEST_AGENT_HOLD"] == "1" ? 8_000_000_000 : 0
    }

    private static func closedRepositoryWindow(
        for security: SecurityID,
        now: Date,
        count: Int
    ) -> (bars: [KLineBar], now: Date)? {
        let calendar = CompositeTradingCalendar()
        let session = RepositoryKlineMapping.sessionRules(for: security.market)
        let nowMs = now.timeIntervalSince1970 * 1_000
        var cursor = now.addingTimeInterval(-400 * 86_400).timeIntervalSince1970 * 1_000
        var opens: [Double] = []
        for _ in 0..<500 {
            guard let next = calendar.expectedNextOpenMs(
                afterOpenMs: cursor,
                timeframe: RepositoryKlineMapping.timeframe,
                sessionKey: session.sessionKey
            ) else { break }
            if next >= nowMs { break }
            if let close = calendar.expectedCloseMs(
                openMs: next,
                timeframe: RepositoryKlineMapping.timeframe,
                sessionKey: session.sessionKey
            ), close <= nowMs {
                opens.append(next)
            }
            cursor = next
        }
        let needed = min(max(count, 1), RepositoryKlineMapping.requiredClosedBarCount)
        guard opens.count >= needed else { return nil }
        let bars = Array(opens.suffix(needed)).enumerated().map { index, openMs in
            KLineBar(
                date: Date(timeIntervalSince1970: openMs / 1_000),
                open: 10 + Double(index) * 0.01,
                high: 10.8 + Double(index) * 0.01,
                low: 9.4 + Double(index) * 0.01,
                close: 10.3 + Double(index) * 0.01,
                volume: 1_000,
                amount: 10_000
            )
        }
        return (bars, now)
    }

    private static func tokenChunks(_ text: String) -> [String] {
        var chunks: [String] = []
        var index = text.startIndex
        while index < text.endIndex {
            let end = text.index(index, offsetBy: 24, limitedBy: text.endIndex) ?? text.endIndex
            chunks.append(String(text[index..<end]))
            index = end
        }
        return chunks
    }

    private static let validStage1JSON = compactJSON([
        "cycle_position": "normal_channel",
        "direction": "bearish",
        "diagnosis_confidence": 0.55,
        "market_phase": "trending",
        "detected_patterns": [] as [String],
        "key_signals": ["ema_slope"],
        "htf_context": "日线",
        "entry_setup": "等待",
        "strategy_files_needed": [] as [String],
        "bar_by_bar_summary": [[
            "bar": "K1",
            "role": "structure",
            "bar_type": "other",
            "context_effect": "neutral",
            "follow_through": "pending",
            "trapped_side": "unknown",
            "reason": "fixture",
        ]],
        "gate_trace": [[
            "node_id": "2.1",
            "question": "趋势是否完好？",
            "answer": "是",
            "reason": "夹具模型节点",
            "bar_range": "K8-K1",
        ]] as [[String: Any]],
        "gate_result": "proceed",
    ])

    private static let waitStage1JSON = compactJSON([
        "cycle_position": "normal_channel",
        "direction": "bearish",
        "diagnosis_confidence": 0.55,
        "market_phase": "trending",
        "detected_patterns": [] as [String],
        "key_signals": ["ema_slope"],
        "htf_context": "日线",
        "entry_setup": "等待",
        "strategy_files_needed": [] as [String],
        "bar_by_bar_summary": [[
            "bar": "K1",
            "role": "structure",
            "bar_type": "other",
            "context_effect": "neutral",
            "follow_through": "pending",
            "trapped_side": "unknown",
            "reason": "fixture",
        ]],
        "gate_trace": [] as [Any],
        "gate_result": "wait",
    ])

    private static let safetyVetoStage2JSON = compactJSON([
        "decision": [
            "order_type": "限价单",
            "order_direction": "做多",
            "entry_price": 10,
            "stop_loss_price": 11,
            "take_profit_price": 12,
            "reasoning": "夹具给出无法通过几何校验的三价。",
            "diagnosis_confidence": 0.55,
            "diagnosis_confidence_reasoning": "通道完好。",
            "trade_confidence": 0.4,
            "trade_confidence_reasoning": "几何将被否决。",
            "key_factors": ["结构"],
            "watch_points": ["失效"],
            "risk_assessment": "几何否决",
        ],
        "diagnosis_summary": [
            "cycle_position": "normal_channel",
            "direction": "bullish",
        ],
        "decision_trace": [] as [Any],
        "terminal": [
            "outcome": "trade",
            "node_id": "10.3",
            "label": "限价",
        ],
        "next_bar_prediction": [
            "unpredictable": true,
            "reasoning": "已关闭",
            "features_used": ["stage1_diagnosis"],
        ],
        "next_cycle_prediction": [
            "unpredictable": true,
            "reasoning": "已关闭",
            "features_used": ["stage1_diagnosis"],
        ],
    ])

    private static let validStage2JSON = compactJSON([
        "decision": [
            "order_type": "不下单",
            "reasoning": "等待更清晰的结构。",
            "diagnosis_confidence": 0.55,
            "diagnosis_confidence_reasoning": "通道未破坏。",
            "trade_confidence": 0,
            "trade_confidence_reasoning": "不下单。",
            "key_factors": ["结构"],
            "watch_points": ["突破"],
            "risk_assessment": "观望",
        ],
        "diagnosis_summary": [
            "cycle_position": "normal_channel",
            "direction": "bullish",
        ],
        "decision_trace": [[
            "node_id": "10.3",
            "question": "是否满足入场？",
            "answer": "否",
            "reason": "夹具阶段二节点",
            "bar_range": "K5-K1",
        ]] as [[String: Any]],
        "terminal": [
            "outcome": "wait",
            "node_id": "10.3",
            "label": "不下单",
        ],
        "next_bar_prediction": [
            "unpredictable": true,
            "reasoning": "已关闭",
            "features_used": ["stage1_diagnosis"],
        ],
        "next_cycle_prediction": [
            "unpredictable": true,
            "reasoning": "已关闭",
            "features_used": ["stage1_diagnosis"],
        ],
    ])

    private static func compactJSON(_ object: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [])
        return String(data: data, encoding: .utf8)!
    }
}
#endif
