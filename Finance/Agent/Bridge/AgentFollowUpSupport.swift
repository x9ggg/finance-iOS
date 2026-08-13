import CryptoKit
import Foundation

/// Follow-up grounding types extracted from FA_desktop RunRelationships. The
/// reanalysis, alternative-model, archive, and model-comparison portions of that
/// file are intentionally not ported.
struct AnalysisSnapshotIdentity: Hashable, Sendable, Codable, Equatable {
    let seriesIdentityKey: String
    let k1OpenTimeUTCMs: Double
    let closedBarCount: Int
    let barsFingerprint: String

    init(snapshot: AnalysisSnapshot) {
        seriesIdentityKey = snapshot.series.identityKey
        k1OpenTimeUTCMs = snapshot.k1OpenTimeUTCMs
        closedBarCount = snapshot.closedBars.count
        barsFingerprint = Self.fingerprint(bars: snapshot.closedBars)
    }

    func matches(_ other: AnalysisSnapshotIdentity) -> Bool {
        seriesIdentityKey == other.seriesIdentityKey
            && abs(k1OpenTimeUTCMs - other.k1OpenTimeUTCMs) < 0.5
            && closedBarCount == other.closedBarCount
            && barsFingerprint == other.barsFingerprint
    }

    static func fingerprint(bars: [KlineBar]) -> String {
        var parts: [String] = []
        parts.reserveCapacity(bars.count)
        for bar in bars {
            parts.append(
                "\(Int(bar.tsOpen)):\(bar.open):\(bar.high):\(bar.low):\(bar.close):"
                    + "\(bar.volume):\(bar.closed ? 1 : 0)"
            )
        }
        let digest = SHA256.hash(data: Data(parts.joined(separator: "|").utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

struct FollowUpEvent: Sendable, Codable, Equatable {
    let id: String
    let sourceRunID: AnalysisRunID
    let snapshotIdentity: AnalysisSnapshotIdentity
    let turnNumber: Int
    let userText: String
    let assistantText: String
    let reasoningText: String?
    let createdAtUTC: Date
    let cancelled: Bool
    let usage: FollowUpUsage

    struct FollowUpUsage: Sendable, Codable, Equatable {
        var promptTokens: Int
        var cachedPromptTokens: Int
        var completionTokens: Int
        var totalTokens: Int

        init(from usage: AIUsage = AIUsage()) {
            promptTokens = usage.promptTokens
            cachedPromptTokens = usage.cachedPromptTokens
            completionTokens = usage.completionTokens
            totalTokens = usage.totalTokens
        }
    }
}

enum RunRelationshipError: Error, Equatable, LocalizedError {
    case snapshotMismatch(expected: AnalysisSnapshotIdentity, got: AnalysisSnapshotIdentity)
    case emptyUserText

    var errorDescription: String? {
        switch self {
        case .snapshotMismatch:
            return "Follow-up Event 必须使用源 Analysis Run 的原始 Analysis Snapshot，禁止刷新 K 线。"
        case .emptyUserText:
            return "追问内容不能为空。"
        }
    }
}

enum RunRelationshipService {
    static func makeFollowUpEvent(
        sourceRunID: AnalysisRunID,
        sourceSnapshot: AnalysisSnapshot,
        proposedSnapshot: AnalysisSnapshot,
        turnNumber: Int,
        userText: String,
        assistantText: String = "",
        reasoningText: String? = nil,
        usage: AIUsage = AIUsage(),
        cancelled: Bool = false,
        now: Date = Date(),
        id: String = UUID().uuidString.lowercased()
    ) throws -> FollowUpEvent {
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RunRelationshipError.emptyUserText }

        let sourceID = AnalysisSnapshotIdentity(snapshot: sourceSnapshot)
        let proposedID = AnalysisSnapshotIdentity(snapshot: proposedSnapshot)
        guard sourceID.matches(proposedID) else {
            throw RunRelationshipError.snapshotMismatch(expected: sourceID, got: proposedID)
        }

        return FollowUpEvent(
            id: id,
            sourceRunID: sourceRunID,
            snapshotIdentity: sourceID,
            turnNumber: turnNumber,
            userText: trimmed,
            assistantText: assistantText,
            reasoningText: reasoningText,
            createdAtUTC: now,
            cancelled: cancelled,
            usage: FollowUpEvent.FollowUpUsage(from: usage)
        )
    }

    static func makeFollowUpEventOnSourceSnapshot(
        sourceRunID: AnalysisRunID,
        sourceSnapshot: AnalysisSnapshot,
        turnNumber: Int,
        userText: String,
        assistantText: String = "",
        reasoningText: String? = nil,
        usage: AIUsage = AIUsage(),
        cancelled: Bool = false,
        now: Date = Date(),
        id: String = UUID().uuidString.lowercased()
    ) throws -> FollowUpEvent {
        try makeFollowUpEvent(
            sourceRunID: sourceRunID,
            sourceSnapshot: sourceSnapshot,
            proposedSnapshot: sourceSnapshot,
            turnNumber: turnNumber,
            userText: userText,
            assistantText: assistantText,
            reasoningText: reasoningText,
            usage: usage,
            cancelled: cancelled,
            now: now,
            id: id
        )
    }
}
