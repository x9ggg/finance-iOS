import CryptoKit
import Foundation

/// iOS platform paths for analysis traces. Caches are excluded from backups by
/// platform policy and no settings or conversation history is stored here.
enum AgentCorePaths {
    static let cacheRoot: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("FinanceAgent", isDirectory: true)
    }()

    static let recordsPendingDir = cacheRoot.appendingPathComponent("records/pending", isDirectory: true)
}

/// The prompt folders are blue directory references in the application target,
/// so their stable runtime roots are available directly from the main bundle.
enum FinanceAgentResourceBundle {
    private final class Anchor {}

    static let current: Bundle = {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("prompts"),
           FileManager.default.fileExists(atPath: url.path) {
            return Bundle.main
        }
        return Bundle(for: Anchor.self)
    }()
}

/// Exact declaration extracted from FA_desktop's market coordination layer.
/// The market coordinator itself is intentionally not ported.
enum ProviderTrustTier: String, Sendable, Equatable, Codable, CaseIterable {
    case official
    case community
    case unofficial

    var displayName: String {
        switch self {
        case .official: return "Official"
        case .community: return "Community"
        case .unofficial: return "Unofficial"
        }
    }
}

/// Exact redaction helper extracted from FA_desktop's keychain utility. No
/// keychain read/write implementation is included in this ticket.
enum MaskSecret {
    static func mask(_ secret: String) -> String {
        guard secret.count > 8 else { return String(repeating: "*", count: secret.count) }
        return "\(secret.prefix(4))****\(secret.suffix(4))"
    }

    static func sanitize(_ text: String, apiKey: String) -> String {
        guard !apiKey.isEmpty else { return text }
        return text.replacingOccurrences(of: apiKey, with: mask(apiKey))
    }
}

/// Only the version identity is needed by analysis traces. The replay engine is
/// out of scope and is not present in the application target.
enum ReplayPolicyVersion: String, Sendable, Codable, Equatable, CaseIterable {
    case v1 = "replay-policy-v1"
    static let current: ReplayPolicyVersion = .v1
}

/// Exact Strategy Version section extracted from FA_desktop RunRelationships,
/// with the mechanical AppSettings -> AgentCoreSettings rename.
struct StrategyVersion: Hashable, Sendable, Codable, Equatable {
    let modelID: String
    let baseURL: String
    let decisionStance: String
    let promptBundleHash: String
    let materialRulesVersion: String
    let replayPolicyVersion: String

    var identityKey: String {
        [
            modelID,
            baseURL,
            decisionStance,
            promptBundleHash,
            materialRulesVersion,
            replayPolicyVersion,
        ].joined(separator: "|")
    }

    var displaySummary: String {
        "\(modelID) · stance \(decisionStance) · prompts \(String(promptBundleHash.prefix(8)))"
    }

    static func from(
        settings: AgentCoreSettings,
        promptBundleHash: String? = nil,
        materialRulesVersion: String = ProgramRuleVersions.materialRules,
        replayPolicyVersion: String = ProgramRuleVersions.replayPolicy
    ) -> StrategyVersion {
        StrategyVersion(
            modelID: settings.provider.model,
            baseURL: settings.provider.baseURL,
            decisionStance: settings.general.decisionStance.rawValue,
            promptBundleHash: promptBundleHash ?? PromptBundleIdentity.composedHash(settings: settings),
            materialRulesVersion: materialRulesVersion,
            replayPolicyVersion: replayPolicyVersion
        )
    }
}

enum ProgramRuleVersions {
    static let materialRules = "material-rules-v1"
    static let replayPolicy = ReplayPolicyVersion.current.rawValue
}

enum PromptBundleIdentity {
    static let currentHash: String = {
        var hasher = SHA256()
        let fileManager = FileManager.default
        let directories = ["prompts", "prompts_internal"]

        for directory in directories {
            hasher.update(data: Data("dir:\(directory)\n".utf8))
            guard let root = FinanceAgentResourceBundle.current.resourceURL?.appendingPathComponent(directory),
                  let enumerator = fileManager.enumerator(
                    at: root,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                  ) else { continue }

            let files = enumerator.compactMap { $0 as? URL }.filter { url in
                (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }.sorted { $0.path < $1.path }

            for url in files {
                let relativePath = String(url.path.dropFirst(root.path.count))
                hasher.update(data: Data("file:\(directory)\(relativePath)\n".utf8))
                if let data = try? Data(contentsOf: url) {
                    hasher.update(data: data)
                } else {
                    hasher.update(data: Data("unreadable\n".utf8))
                }
            }
        }

        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }()

    static func composedHash(settings: AgentCoreSettings) -> String {
        let composition = [
            "resources=\(currentHash)",
            "stage1_pattern_briefs=\(settings.prompt.stage1InjectPatternBriefs)",
            "stage2_full_library=\(settings.prompt.stage2LoadFullStrategyLibrary)",
            "next_bar_prediction=\(settings.general.enableNextBarPrediction)",
        ].joined(separator: "|")
        let digest = SHA256.hash(data: Data(composition.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
