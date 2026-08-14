import Foundation

struct AgentAnalysisCacheKey: Hashable, Sendable, Equatable {
    var code: String
    var tradingDay: String
    var model: String
    var stance: String

    static func make(
        security: SecurityID,
        settings: AgentCoreSettings,
        now: Date = Date(),
        calendar: TradingCalendarProviding = CompositeTradingCalendar()
    ) -> AgentAnalysisCacheKey {
        AgentAnalysisCacheKey(
            code: security.id,
            tradingDay: AgentAnalysisTradingDay.current(for: security, now: now, calendar: calendar),
            model: settings.provider.model,
            stance: settings.general.decisionStance.rawValue
        )
    }
}

struct AgentAnalysisCacheEntry: Sendable {
    var outcome: AnalysisOutcome
    var closedBarCount: Int
    var streamText: String
    var stage2RawResponse: String?
}

actor AgentAnalysisResultCache {
    static let shared = AgentAnalysisResultCache()

    private var entries: [AgentAnalysisCacheKey: AgentAnalysisCacheEntry] = [:]

    func lookup(_ key: AgentAnalysisCacheKey) -> AgentAnalysisCacheEntry? {
        entries[key]
    }

    func store(_ key: AgentAnalysisCacheKey, entry: AgentAnalysisCacheEntry) {
        entries[key] = entry
    }

    func removeAll() {
        entries.removeAll(keepingCapacity: false)
    }
}

enum AgentAnalysisTradingDay {
    static func current(
        for security: SecurityID,
        now: Date = Date(),
        calendar: TradingCalendarProviding = CompositeTradingCalendar()
    ) -> String {
        let session = RepositoryKlineMapping.sessionRules(for: security.market)
        let nowMs = now.timeIntervalSince1970 * 1_000
        var cursor = now.addingTimeInterval(-400 * 86_400).timeIntervalSince1970 * 1_000
        var lastClosedOpen = nowMs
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
                lastClosedOpen = next
            }
            cursor = next
        }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(identifier: session.ianaTimeZone) ?? TimeZone(secondsFromGMT: 0)!
        let date = Date(timeIntervalSince1970: lastClosedOpen / 1_000)
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            parts.year ?? 1970,
            parts.month ?? 1,
            parts.day ?? 1
        )
    }
}

enum AgentCachedAnalysisResult: Sendable {
    case hit(AgentAnalysisCacheEntry)
    case ineligible(DataQualityNoPlanOutcome)
    case failed(String)
    case finished(closedBarCount: Int, outcome: AnalysisOutcome)
}

enum AgentCachedAnalysisRunner {
    static func run(
        security: SecurityID,
        settings: AgentCoreSettings,
        now: Date = Date(),
        cache: AgentAnalysisResultCache = .shared,
        cancel: CancelToken,
        callbacks: StreamCallbacks,
        load: () async throws -> AgentSnapshotLoadResult,
        makeClient: () -> any LLMStreamingClient,
        traceDirectory: URL? = AgentCorePaths.recordsPendingDir
    ) async -> AgentCachedAnalysisResult {
        let key = AgentAnalysisCacheKey.make(security: security, settings: settings, now: now)
        if let hit = await cache.lookup(key) {
            return .hit(hit)
        }

        let loaded: AgentSnapshotLoadResult
        do {
            loaded = try await load()
        } catch is CancellationError {
            return .failed("分析已取消")
        } catch {
            return .failed(error.localizedDescription)
        }

        let capture = StreamCapture()
        let wrapped = StreamCallbacks(
            onEvent: callbacks.onEvent,
            onReasoningToken: callbacks.onReasoningToken,
            onContentToken: { stage, chunk in
                if stage == .stage2 { capture.append(chunk) }
                callbacks.onContentToken(stage, chunk)
            },
            onRoundRecorded: { round in
                if round.stage == .stage2 { capture.stage2Raw = round.rawResponse }
                callbacks.onRoundRecorded(round)
            },
            onUsage: callbacks.onUsage
        )

        let result = await AgentAnalysisPipeline.run(
            loaded: loaded,
            settings: settings,
            cancel: cancel,
            callbacks: wrapped,
            makeClient: makeClient,
            traceDirectory: traceDirectory
        )
        switch result {
        case .ineligible(let outcome):
            return .ineligible(outcome)
        case .failed(let message):
            return .failed(message)
        case .finished(let closedBarCount, let outcome):
            if shouldCache(outcome) {
                await cache.store(
                    key,
                    entry: AgentAnalysisCacheEntry(
                        outcome: outcome,
                        closedBarCount: closedBarCount,
                        streamText: capture.streamText,
                        stage2RawResponse: capture.stage2Raw
                    )
                )
            }
            return .finished(closedBarCount: closedBarCount, outcome: outcome)
        }
    }

    private final class StreamCapture: @unchecked Sendable {
        private let lock = NSLock()
        private var tokens = ""
        private var raw: String?

        var streamText: String {
            lock.lock(); defer { lock.unlock() }
            return tokens
        }

        var stage2Raw: String? {
            get {
                lock.lock(); defer { lock.unlock() }
                return raw
            }
            set {
                lock.lock(); raw = newValue; lock.unlock()
            }
        }

        func append(_ chunk: String) {
            lock.lock(); tokens += chunk; lock.unlock()
        }
    }

    private static func shouldCache(_ outcome: AnalysisOutcome) -> Bool {
        switch outcome.terminalStatus {
        case .succeeded:
            return true
        case .failed, .cancelled, .none:
            return false
        }
    }
}
