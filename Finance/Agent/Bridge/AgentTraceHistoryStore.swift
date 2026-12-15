import Foundation

enum AgentTracePlanSummary: Equatable, Sendable {
    case referencePlan(ReferenceTradingPlan)
    case noPlan
    case incomplete
}

struct AgentTraceHistoryRecord: Equatable, Sendable, Identifiable {
    var id: String { runID.value }

    let runID: AnalysisRunID
    let security: SecurityID?
    let symbolCode: String
    let startedAtUTC: Date
    let terminalStatus: AnalysisRunTerminalStatus
    let modelID: String
    let decisionStance: DecisionStance?
    /// Latest closed daily bar close at snapshot time; `nil` when absent — never `0`.
    let snapshotClose: Double?
    let closedBarCount: Int
    let providerID: String
    let diagnosis: AgentStage1DiagnosisModel?
    let planSummary: AgentTracePlanSummary
    let resultModel: AgentAnalysisResultModel?
    let strategyFiles: [String]
}

struct AgentTracePostHocComparison: Equatable, Sendable {
    let snapshotClose: Double?
    let latestPrice: Double?
    let changePercent: Double?

    static func evaluate(snapshotClose: Double?, latestPrice: Double?) -> AgentTracePostHocComparison {
        let validSnapshot = snapshotClose.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let validLatest = latestPrice.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let pct: Double?
        if let base = validSnapshot, let current = validLatest {
            pct = ((current - base) / base) * 100
        } else {
            pct = nil
        }
        return AgentTracePostHocComparison(
            snapshotClose: validSnapshot,
            latestPrice: validLatest,
            changePercent: pct
        )
    }
}

/// Reads durable `AnalysisTrace` JSON records written by `TwoStageOrchestrator`
/// in `AgentCorePaths.recordsPendingDir`. Corrupted, incomplete, or foreign JSON
/// files are ignored without throwing.
enum AgentTraceHistoryLoader {
    static func loadRecords(
        in directory: URL = AgentCorePaths.recordsPendingDir,
        filterSecurity: SecurityID? = nil,
        limit: Int = 50
    ) -> [AgentTraceHistoryRecord] {
        guard limit > 0,
              let urls = try? FileManager.default.contentsOfDirectory(
                  at: directory,
                  includingPropertiesForKeys: nil,
                  options: [.skipsHiddenFiles]
              ) else {
            return []
        }

        var records: [AgentTraceHistoryRecord] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  let doc = try? JSONValue.parse(text),
                  let record = parseRecord(from: doc) else {
                continue
            }
            if let filterSecurity, record.security != filterSecurity {
                continue
            }
            records.append(record)
        }

        records.sort { lhs, rhs in
            if lhs.startedAtUTC != rhs.startedAtUTC {
                return lhs.startedAtUTC > rhs.startedAtUTC
            }
            return lhs.runID.value > rhs.runID.value
        }
        return records.count > limit ? Array(records.prefix(limit)) : records
    }

    @discardableResult
    static func deleteRecord(
        runID: AnalysisRunID,
        in directory: URL = AgentCorePaths.recordsPendingDir
    ) -> Bool {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return false
        }

        var removed = false
        for url in urls where url.pathExtension.lowercased() == "json" {
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  let doc = try? JSONValue.parse(text),
                  let record = parseRecord(from: doc),
                  record.runID == runID else {
                continue
            }
            if (try? FileManager.default.removeItem(at: url)) != nil {
                removed = true
            }
        }
        return removed
    }

    private static func parseRecord(from doc: JSONValue) -> AgentTraceHistoryRecord? {
        guard doc["trace_schema_version"].stringValue == TraceSchemaVersion.current,
              hasValidIntegrityEnvelope(doc["integrity"]) else {
            return nil
        }

        let run = doc["run"]
        guard let rawRunID = run["run_id"].stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawRunID.isEmpty,
              let rawStatus = run["terminal_status"].stringValue,
              let terminalStatus = AnalysisRunTerminalStatus(rawValue: rawStatus),
              let startedAt = parseStartedAt(run: run, meta: doc["meta"]) else {
            return nil
        }

        let series = doc["analysis_snapshot"]["series"]
        let exchange = (series["exchange_or_venue"].stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceSymbol = (series["source_symbol"].stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let security = decodeSecurity(exchange: exchange, sourceSymbol: sourceSymbol)
        let fallbackLabel = (doc["meta"]["symbol"].stringValue ?? sourceSymbol)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let symbolCode = security?.code ?? (sourceSymbol.isEmpty ? fallbackLabel : sourceSymbol)
        guard !symbolCode.isEmpty else { return nil }

        let modelID = (run["model"].stringValue ?? doc["meta"]["model"].stringValue ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let stanceRaw = run["decision_stance"].stringValue ?? doc["meta"]["decision_stance"].stringValue
        let stance = stanceRaw.flatMap(DecisionStance.init(rawValue:))

        let bars = doc["kline_data"].arrayValue ?? doc["analysis_snapshot"]["closed_bars"].arrayValue ?? []
        let snapshotClose = extractSnapshotClose(from: bars)
        let barCount = doc["meta"]["bar_count"].intValue ?? bars.count

        let stage1JSON = doc["final_output"]["stage1_diagnosis"].isNull
            ? doc["stage1_diagnosis"]
            : doc["final_output"]["stage1_diagnosis"]
        let stage2JSON = doc["final_output"]["stage2_decision"].isNull
            ? doc["stage2_decision"]
            : doc["final_output"]["stage2_decision"]

        let diagnosis: AgentStage1DiagnosisModel?
        if stage1JSON.objectValue != nil {
            diagnosis = AgentOutcomeProjection.diagnosis(from: AnalysisOutcome(stage1: stage1JSON))
        } else {
            diagnosis = nil
        }

        let planSummary = extractPlanSummary(terminalStatus: terminalStatus, stage2JSON: stage2JSON)
        let referencePlan: ReferenceTradingPlan?
        if case .referencePlan(let plan) = planSummary {
            referencePlan = plan
        } else {
            referencePlan = nil
        }
        let resultModel = terminalStatus == .succeeded
            ? AgentOutcomeProjection.sealedResult(stage2: stage2JSON, referencePlan: referencePlan)
            : nil
        let providerID = (doc["meta"]["provider_id"].stringValue
            ?? doc["analysis_snapshot"]["provenance"]["provider_id"].stringValue
            ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawStrategies = doc["final_output"]["strategy_files_used"].arrayValue
            ?? doc["strategy_files_used"].arrayValue
            ?? []
        let strategyFiles = rawStrategies.compactMap { item -> String? in
            guard let s = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
                return nil
            }
            return s
        }

        return AgentTraceHistoryRecord(
            runID: AnalysisRunID(rawRunID),
            security: security,
            symbolCode: symbolCode,
            startedAtUTC: startedAt,
            terminalStatus: terminalStatus,
            modelID: modelID,
            decisionStance: stance,
            snapshotClose: snapshotClose,
            closedBarCount: max(0, barCount),
            providerID: providerID,
            diagnosis: diagnosis,
            planSummary: planSummary,
            resultModel: resultModel,
            strategyFiles: strategyFiles
        )
    }

    private static func hasValidIntegrityEnvelope(_ integrity: JSONValue) -> Bool {
        guard integrity["algorithm"].stringValue == "SHA-256",
              let digest = integrity["content_sha256"].stringValue,
              digest.count == 64 else {
            return false
        }
        return digest.unicodeScalars.allSatisfy { scalar in
            ("0"..."9").contains(scalar) || ("a"..."f").contains(scalar) || ("A"..."F").contains(scalar)
        }
    }

    private static func parseStartedAt(run: JSONValue, meta: JSONValue) -> Date? {
        if let iso = run["started_at_utc"].stringValue {
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: iso) { return date }

            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            if let date = plain.date(from: iso) { return date }
        }
        if let ms = meta["timestamp_local_ms"].doubleValue, ms.isFinite, ms > 0 {
            return Date(timeIntervalSince1970: ms / 1_000)
        }
        return nil
    }

    private static func decodeSecurity(exchange: String, sourceSymbol: String) -> SecurityID? {
        guard !sourceSymbol.isEmpty else { return nil }
        let market: Market?
        switch exchange.uppercased() {
        case "SSE", "SH":
            market = .sh
        case "SZSE", "SZ":
            market = .sz
        case "HKEX", "HK":
            market = .hk
        case "NYSE", "NASDAQ", "AMEX", "US":
            market = .us
        default:
            market = nil
        }
        guard let market else { return nil }
        return SecurityID(market: market, code: sourceSymbol)
    }

    private static func extractSnapshotClose(from bars: [JSONValue]) -> Double? {
        let head = bars.first(where: { $0["seq"].intValue == 1 }) ?? bars.first
        guard let close = head?["close"].doubleValue, close.isFinite, close > 0 else {
            return nil
        }
        return close
    }

    private static func extractPlanSummary(
        terminalStatus: AnalysisRunTerminalStatus,
        stage2JSON: JSONValue
    ) -> AgentTracePlanSummary {
        guard terminalStatus == .succeeded else { return .incomplete }
        if let decisionObj = stage2JSON["decision"].objectValue,
           let plan = ReferenceTradingPlan.parse(from: decisionObj).plan {
            return .referencePlan(plan)
        }
        return .noPlan
    }
}
