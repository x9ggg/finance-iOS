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

/// Maintenance-only store retained for explicit user cache clearing. The analysis
/// runner never reads from or writes to this store, so it cannot restore a visit.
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

enum AgentAnalysisResult: Sendable {
    case failed(String)
    case finished(closedBarCount: Int, outcome: AnalysisOutcome)
    case locallyCompleted(closedBarCount: Int, snapshot: AnalysisSnapshot)
}

enum AgentAnalysisRunner {
    static func run(
        settings: AgentCoreSettings,
        cancel: CancelToken,
        callbacks: StreamCallbacks,
        load: () async throws -> AgentSnapshotLoadResult,
        makeClient: () -> any LLMStreamingClient,
        traceDirectory: URL? = AgentCorePaths.recordsPendingDir,
        readiness: AgentModelServiceReadiness? = nil,
        session: AgentAnalysisRunSession? = nil,
        generation: Int = 0,
        onProgress: (@Sendable (AgentAnalysisPipelineProgress) -> Void)? = nil
    ) async -> AgentAnalysisResult {
        let box = ProgressBox(onProgress: onProgress)

        func publish() async {
            await session?.acceptProgress(box.snapshot(), generation: generation)
        }

        func finish(_ result: AgentAnalysisResult) async -> AgentAnalysisResult {
            await publish()
            await session?.acceptResult(result, generation: generation)
            return result
        }

        func abort(_ message: String, failing step: AgentAnalysisPipelineStep) async -> AgentAnalysisResult {
            box.mutate { progress in
                progress.update(step, state: .failed, detail: .failure(message))
                progress.skipRemaining(after: step)
            }
            return await finish(.failed(message))
        }

        box.mutate { $0.update(.configuration, state: .inProgress) }
        await publish()
        if cancel.isCancelled {
            return await abort("分析已取消", failing: .configuration)
        }
        let resolvedReadiness = readiness ?? AgentModelServiceReadiness(
            settings: settings,
            providerKind: .generic,
            hasCredential: true
        )
        if let failure = resolvedReadiness.failureMessage() {
            return await abort(failure, failing: .configuration)
        }
        box.mutate { $0.update(.configuration, state: .completed) }
        await publish()

        box.mutate { $0.update(.dailyKline, state: .inProgress) }
        await publish()
        if cancel.isCancelled {
            return await abort("分析已取消", failing: .dailyKline)
        }

        let loaded: AgentSnapshotLoadResult
        do {
            loaded = try await load()
        } catch is CancellationError {
            return await abort("分析已取消", failing: .dailyKline)
        } catch {
            return await abort(error.localizedDescription, failing: .dailyKline)
        }
        if cancel.isCancelled {
            return await abort("分析已取消", failing: .dailyKline)
        }

        switch loaded {
        case .failed(let message):
            return await abort(message, failing: .dailyKline)
        case .eligible(let snapshot, let closedBarCount, let diagnostics):
            box.mutate {
                $0.setDiagnostics(diagnostics)
                $0.update(.dailyKline, state: .completed, detail: .candleCount(closedBarCount))
            }
            await publish()

            box.mutate { $0.update(.localFeatures, state: .inProgress) }
            await publish()
            if cancel.isCancelled {
                return await abort("分析已取消", failing: .localFeatures)
            }
            _ = snapshot.asKlineFrame()
            if closedBarCount < AgentKlineQualityDiagnostics.minimumModelClosedBarCount {
                box.mutate { progress in
                    progress.update(.localFeatures, state: .completed, detail: .partial)
                    progress.update(.stage1, state: .skipped)
                    progress.update(.stage2, state: .skipped)
                }
                return await finish(.locallyCompleted(closedBarCount: closedBarCount, snapshot: snapshot))
            }
            box.mutate { $0.update(.localFeatures, state: .completed) }
            await publish()

            let wrapped = StreamCallbacks(
                onEvent: { event in
                    box.apply(event)
                    callbacks.onEvent(event)
                },
                onReasoningToken: callbacks.onReasoningToken,
                onContentToken: callbacks.onContentToken,
                onRoundRecorded: callbacks.onRoundRecorded,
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
            return await finish(seal(result, box: box))
        }
    }

    private static func seal(
        _ result: AgentAnalysisSessionResult,
        box: ProgressBox
    ) -> AgentAnalysisResult {
        switch result {
        case .failed(let message):
            box.mutate { progress in
                progress.failInFlight(detail: .failure(message))
                if progress.status(for: .stage1).state == .waiting {
                    progress.update(.stage1, state: .failed, detail: .failure(message))
                    progress.update(.stage2, state: .skipped)
                } else if progress.status(for: .stage2).state == .waiting
                    || progress.status(for: .stage2).state == .inProgress {
                    progress.update(.stage2, state: .failed, detail: .failure(message))
                }
            }
            return .failed(message)
        case .finished(let closedBarCount, let outcome):
            if outcome.terminalStatus?.rawValue == "cancelled" {
                box.mutate { $0.failInFlight(detail: .failure("分析已取消")) }
                return .failed("分析已取消")
            }
            if outcome.terminalStatus?.rawValue == "failed" {
                let message = outcome.errorMessage ?? "分析失败"
                box.mutate { progress in
                    if outcome.stage1 == nil {
                        progress.update(.stage1, state: .failed, detail: .failure(message))
                        progress.update(.stage2, state: .skipped)
                    } else {
                        progress.update(.stage1, state: .completed)
                        progress.update(.stage2, state: .failed, detail: .failure(message))
                    }
                }
                return .finished(closedBarCount: closedBarCount, outcome: outcome)
            }
            box.mutate { progress in
                if outcome.gateShortcircuited {
                    progress.update(.stage1, state: .completed, detail: .watchAndWait)
                    progress.update(.stage2, state: .skipped, detail: .skipped)
                } else {
                    progress.update(.stage1, state: .completed)
                    progress.update(.stage2, state: .completed)
                }
            }
            return .finished(closedBarCount: closedBarCount, outcome: outcome)
        }
    }

    private final class ProgressBox: @unchecked Sendable {
        private let lock = NSLock()
        private var progress = AgentAnalysisPipelineProgress.fresh()
        private let onProgress: (@Sendable (AgentAnalysisPipelineProgress) -> Void)?

        init(onProgress: (@Sendable (AgentAnalysisPipelineProgress) -> Void)?) {
            self.onProgress = onProgress
        }

        func snapshot() -> AgentAnalysisPipelineProgress {
            lock.lock(); defer { lock.unlock() }
            return progress
        }

        func mutate(_ body: (inout AgentAnalysisPipelineProgress) -> Void) {
            lock.lock()
            body(&progress)
            let next = progress
            lock.unlock()
            onProgress?(next)
        }

        func apply(_ event: OrchestratorEvent) {
            mutate { progress in
                switch event {
                case .stage1Started, .stage1Retry:
                    progress.update(.stage1, state: .inProgress)
                case .stage1Done:
                    progress.update(.stage1, state: .completed)
                case .stage1Failed(let message):
                    progress.update(.stage1, state: .failed, detail: .failure(message))
                    progress.update(.stage2, state: .skipped)
                case .stage2Started:
                    progress.update(.stage2, state: .inProgress)
                case .stage2Retry:
                    progress.update(.stage2, state: .inProgress)
                case .stage2Done:
                    if progress.status(for: .stage2).state != .skipped {
                        progress.update(.stage2, state: .completed)
                    }
                case .stage2Failed(let message):
                    progress.update(.stage2, state: .failed, detail: .failure(message))
                case .cancelled:
                    progress.failInFlight(detail: .failure("分析已取消"))
                case .insufficientData(let message):
                    progress.update(.localFeatures, state: .failed, detail: .failure(message))
                    progress.update(.stage1, state: .skipped)
                    progress.update(.stage2, state: .skipped)
                case .runCreated, .recordSaved:
                    break
                }
            }
        }
    }
}
