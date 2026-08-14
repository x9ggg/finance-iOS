import Foundation

enum AgentFollowUpSuggestion: String, CaseIterable, Identifiable, Sendable {
    case direction
    case invalidation
    case peers
    case geometry

    var id: String { rawValue }

    var accessibilityIdentifier: String { "agent.followup.chip.\(rawValue)" }

    var text: String {
        switch self {
        case .direction:
            return "程序投票的方向依据是什么？"
        case .invalidation:
            return "结构失效位在哪，破了意味着什么？"
        case .peers:
            return "和同业比，这只股票算强还是弱？"
        case .geometry:
            return "最近几根 K 线的逐棒几何怎么读？"
        }
    }

    var isPeerComparison: Bool { self == .peers }
}

enum AgentFollowUpCopy {
    static let crossSectionNotice = String(localized: "本次分析未纳入板块横截面数据。")

    static func isPeerComparison(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == AgentFollowUpSuggestion.peers.text { return true }
        let needles = ["同业", "板块", "横截面", "相对强弱", "同行", "成分股"]
        return needles.contains { trimmed.contains($0) }
    }

    static func matchingSuggestion(_ text: String) -> AgentFollowUpSuggestion? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return AgentFollowUpSuggestion.allCases.first { $0.text == trimmed }
    }
}

enum AgentFollowUpRecord {
    static func make(
        security: SecurityID,
        settings: AgentCoreSettings,
        outcome: AnalysisOutcome?,
        quality: DataQualityNoPlanOutcome?
    ) -> JSONValue {
        var meta: [String: JSONValue] = [
            "symbol": .string(security.code),
            "timeframe": .string(RepositoryKlineMapping.timeframe),
            "bar_count": .number(Double(outcome?.snapshot?.closedBars.count ?? 0)),
            "decision_stance": .string(settings.general.decisionStance.rawValue),
            "ai_provider": .object([
                "model": .string(settings.provider.model),
            ]),
        ]
        if let quality {
            meta["no_plan_source"] = .string("data_quality")
            meta["no_plan_codes"] = .string(quality.issues.map(\.code.rawValue).joined(separator: ","))
        } else if let source = outcome?.noPlanSource {
            meta["no_plan_source"] = .string(source.rawValue)
        }
        return .object([
            "meta": .object(meta),
            "stage1_diagnosis": outcome?.stage1 ?? .object([:]),
            "stage2_decision": outcome?.stage2 ?? .object([:]),
        ])
    }
}

enum AgentFollowUpPrefix {
    static func build(record: JSONValue, snapshot: AnalysisSnapshot?) -> [ChatMessage] {
        var prefix: [ChatMessage] = []
        prefix.append(ChatMessage(role: "system", content: systemRules))

        let meta = record["meta"]
        let metaStable: JSONValue = .object([
            "symbol": meta["symbol"],
            "timeframe": meta["timeframe"],
            "bar_count": meta["bar_count"],
            "decision_stance": meta["decision_stance"],
            "model": meta["ai_provider"]["model"],
            "no_plan_source": meta["no_plan_source"],
        ])
        let ref: JSONValue = .object([
            "meta": metaStable,
            "stage1_diagnosis": record["stage1_diagnosis"].isNull ? .object([:]) : record["stage1_diagnosis"],
            "stage2_decision": record["stage2_decision"].isNull ? .object([:]) : record["stage2_decision"],
        ])
        prefix.append(ChatMessage(
            role: "user",
            content: "## 上次分析结果（仅供参考，不是新的决策任务）\n\n```json\n\(ref.serialized(pretty: true))\n```\n"
        ))
        prefix.append(ChatMessage(role: "assistant", content: recall(record: record, snapshot: snapshot)))
        return prefix
    }

    private static let systemRules =
        "你是 Finance Agent 的【追问助手】（post-analysis advisor），不是在执行新的完整两阶段分析。\n"
        + "你的目标是：优先、直接回答用户当前问题；必要时引用价格行为/关键价位/风险控制。\n"
        + "\n"
        + "严格规则：\n"
        + "1) 默认用自然语言回答；除非用户明确要求 JSON/决策树，否则不要输出二元决策树 JSON。\n"
        + "2) 如果用户问的是【已有仓位管理】（止损/止盈/减仓/持有/加仓）：\n"
        + "   - 只围绕持仓管理回答，不要重新跑完整下单决策。\n"
        + "   - 先给结论（可以/不建议/条件允许），再给依据（结构/关键位/信号），再给风险控制（最大亏损、触发条件）。\n"
        + "3) 如果用户问题信息不足，最多问 1-2 个澄清点（例如仓位大小、入场价、止损距离）。\n"
        + "4) 不要编造数据；以用户消息附带的「源 Analysis Snapshot K线数据」为准"
        + "（固定为源 Analysis Run 的原始快照，禁止当作最新行情）。\n"
        + "5) K线棒型描述（上影线/下影线/实体大小/涨跌方向）必须以「K1数据·程序计算」字段中的数值为准，\n"
        + "   禁止凭记忆或猜测描述棒型特征——程序计算的 upper_wick/lower_wick/body 是唯一可信来源。\n"
        + "6) 若用户要求基于最新行情重新分析，应明确说明需要创建 Reanalysis Run，而不是在本追问中刷新 K 线。\n"
        + "7) 若用户询问同业比较、板块对比、相对强弱或横向截面：必须明确说明"
        + "「本次分析未纳入板块横截面数据」，不得编造板块成分股或同业数值。\n"

    private static func recall(record: JSONValue, snapshot: AnalysisSnapshot?) -> String {
        let s2 = record["stage2_decision"]
        let decision = s2["decision"]
        let orderType = decision["order_type"].stringValue ?? "不下单"
        let orderDir = decision["order_direction"].stringValue
        let reasoning = decision["reasoning"].stringValue ?? ""
        let watchPoints = (decision["watch_points"].arrayValue ?? []).compactMap(\.stringValue)

        var recallParts: [String] = []
        recallParts.append("【上次决策结果】\(orderType)" + (orderDir.map { "（\($0)）" } ?? ""))
        if let snapshot, let k1 = snapshot.asKlineFrame().bars.first {
            recallParts.append(k1ProgramFacts(k1: k1, frame: snapshot.asKlineFrame()))
        }
        if !reasoning.isEmpty {
            let truncated = reasoning.count > 600 ? String(reasoning.prefix(600)) + "…" : reasoning
            recallParts.append("【决策推理摘要】\(truncated)")
        }
        if !watchPoints.isEmpty {
            recallParts.append("【关注点】" + watchPoints.prefix(3).joined(separator: "；"))
        }
        if let source = record["meta"]["no_plan_source"].stringValue, !source.isEmpty {
            recallParts.append("【No-Plan】source=\(source)")
        }
        return recallParts.joined(separator: "\n")
    }

    private static func k1ProgramFacts(k1: KlineBar, frame: KlineFrame) -> String {
        let upperWick = round3(k1.high - max(k1.open, k1.close))
        let lowerWick = round3(min(k1.open, k1.close) - k1.low)
        let body = round3(abs(k1.close - k1.open))
        let fullRange = round3(k1.high - k1.low)
        let bodyRatio = fullRange > 0 ? abs(k1.close - k1.open) / (k1.high - k1.low) : 0
        let directionZH = k1.close < k1.open ? "阴线" : (k1.close > k1.open ? "阳线" : "平盘")
        let prev = frame.bars.count > 1 ? frame.bars[1] : nil
        let programType = KlineFeatures.classifyBar(
            k1,
            prev: prev,
            bodyRatio: fullRange > 0 ? bodyRatio : nil,
            closePosition: fullRange > 0 ? (k1.close - k1.low) / (k1.high - k1.low) : nil
        )
        return "【K1数据·程序计算】K1（最新已收盘）：\(directionZH)，开=\(k1.open)，高=\(k1.high)，"
            + "低=\(k1.low)，收=\(k1.close)，量=\(k1.volume)；"
            + "实体=\(body)（占比\(String(format: "%.0f%%", bodyRatio * 100))），"
            + "上影=\(upperWick)，下影=\(lowerWick)；程序分类：\(programType)。"
    }

    private static func round3(_ value: Double) -> Double { (value * 1000).rounded() / 1000 }
}
