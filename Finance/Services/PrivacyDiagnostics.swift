import Foundation
import OSLog

// MARK: - 敏感内容策略

/// 统一判定日志、诊断导出、说明文案与仓库文档是否混入敏感连接信息。
enum SensitiveContentPolicy {
    private static let fullURLPattern = try! NSRegularExpression(
        pattern: #"https?://[^\s]+"#,
        options: [.caseInsensitive]
    )
    private static let credentialPattern = try! NSRegularExpression(
        pattern: #"(?i)((authorization\s*:\s*bearer\s+)(?!<redacted>)\S+|(cookie\s*:\s*)(?!<redacted>)\S+|api[_-]?key\s*=\s*(?!<redacted>)\S+)"#,
        options: []
    )
    /// 文档与诊断中禁止出现的具体主机/路径片段。
    /// 允许只写公开提供方名称（如 eastmoney.com 域名标识）时不要带完整 path/query。
    private static let forbiddenHosts: [String] = [
        "internal.",
        "internal.host",
        "qt.gtimg.cn",
        "push2delay.eastmoney.com",
        "push2.eastmoney.com",
        "query1.finance.yahoo.com",
        "query2.finance.yahoo.com",
        "hq.sinajs.cn",
        "sinajs.cn/list",
    ]

    static func containsSensitiveContent(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        if fullURLPattern.firstMatch(in: text, options: [], range: range) != nil {
            return true
        }
        if credentialPattern.firstMatch(in: text, options: [], range: range) != nil {
            return true
        }
        let lowered = text.lowercased()
        if forbiddenHosts.contains(where: { lowered.contains($0.lowercased()) }) {
            return true
        }
        if lowered.contains("certificate") && (lowered.contains("internal") || lowered.contains("pinning bypass")) {
            return true
        }
        return false
    }
}

// MARK: - 脱敏

enum PrivacyRedactor {
    private static let urlPattern = try! NSRegularExpression(
        pattern: #"https?://[^\s]+"#,
        options: [.caseInsensitive]
    )
    private static let bearerPattern = try! NSRegularExpression(
        pattern: #"(?i)(authorization\s*:\s*bearer\s+)\S+"#,
        options: []
    )
    private static let cookiePattern = try! NSRegularExpression(
        pattern: #"(?i)(cookie\s*:\s*)\S+"#,
        options: []
    )
    private static let symbolListPattern = try! NSRegularExpression(
        pattern: #"symbols?\s*=\s*\[[^\]]+\]"#,
        options: [.caseInsensitive]
    )
    private static let bodyPattern = try! NSRegularExpression(
        pattern: #"body\s*=\s*\{[^}]*\}"#,
        options: [.caseInsensitive]
    )
    private static let devicePattern = try! NSRegularExpression(
        pattern: #"(?i)(device|idfa|idfv|uuid)\s*=\s*\S+"#,
        options: []
    )

    static func redact(_ text: String) -> String {
        var result = text
        result = replace(urlPattern, in: result, with: "<redacted-url>")
        result = replace(bearerPattern, in: result, with: "$1<redacted>")
        result = replace(cookiePattern, in: result, with: "$1<redacted>")
        result = replace(symbolListPattern, in: result, with: "symbols=<redacted-list>")
        result = replace(bodyPattern, in: result, with: "body=<redacted>")
        result = replace(devicePattern, in: result, with: "$1=<redacted>")
        for host in ["secret.example.com", "qt.gtimg.cn", "eastmoney.com", "finance.yahoo.com", "sinajs.cn"] {
            result = result.replacingOccurrences(of: host, with: "<redacted-host>", options: .caseInsensitive)
        }
        result = result.replacingOccurrences(of: "sh600000", with: "<redacted-symbol>", options: .caseInsensitive)
        result = result.replacingOccurrences(of: "sh.600000", with: "<redacted-symbol>", options: .caseInsensitive)
        result = result.replacingOccurrences(of: "hk.00700", with: "<redacted-symbol>", options: .caseInsensitive)
        result = result.replacingOccurrences(of: "AAPL", with: "<redacted-symbol>")
        result = result.replacingOccurrences(of: "IDFA-1234-5678", with: "<redacted-device>", options: .caseInsensitive)
        return result
    }

    private static func replace(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }
}

// MARK: - 本地隐私日志

enum AppPrivacyLogger {
    private static let logger = Logger(subsystem: "com.nineofour.finance", category: "diagnostics")

    static func notice(_ message: String) {
        let safe = PrivacyRedactor.redact(message)
        logger.notice("\(safe, privacy: .private)")
    }

    static func error(_ message: String) {
        let safe = PrivacyRedactor.redact(message)
        logger.error("\(safe, privacy: .private)")
    }
}

// MARK: - 粗粒度错误与健康

enum DiagnosticErrorCategory: String, CaseIterable, Sendable {
    case network
    case timeout
    case parse
    case unsupported
    case rateLimited
    case unknown

    var displayName: String {
        switch self {
        case .network: return "network"
        case .timeout: return "timeout"
        case .parse: return "parse"
        case .unsupported: return "unsupported"
        case .rateLimited: return "rate_limited"
        case .unknown: return "unknown"
        }
    }

    static func categorize(_ error: Error) -> DiagnosticErrorCategory {
        if let dataError = error as? DataSourceError {
            switch dataError {
            case .network: return .network
            case .timeout: return .timeout
            case .badResponse: return .parse
            case .unsupported: return .unsupported
            case .allSourcesFailed: return .unknown
            }
        }
        let text = error.localizedDescription.lowercased()
        if text.contains("timeout") || text.contains("超时") { return .timeout }
        if text.contains("network") || text.contains("网络") || text.contains("offline") { return .network }
        if text.contains("429") || text.contains("rate") { return .rateLimited }
        return .unknown
    }
}

struct ProviderHealthLine: Equatable, Sendable {
    let provider: String
    let category: DiagnosticErrorCategory
    let count: Int
}

struct DiagnosticReport: Equatable, Sendable {
    let generatedAt: Date
    let appVersion: String
    let buildNumber: String
    let dataSourceMode: String
    let cacheEntries: Int
    let cacheFailures: Int
    let providerHealth: [ProviderHealthLine]
    let recentErrorCategories: [String]

    func redactedText() -> String {
        var lines: [String] = []
        lines.append("Nine finance diagnostic summary")
        lines.append("generated_at=\(ISO8601DateFormatter().string(from: generatedAt))")
        lines.append("app_version=\(appVersion)")
        lines.append("build=\(buildNumber)")
        lines.append("data_source_mode=\(dataSourceMode)")
        lines.append("cache_entries=\(cacheEntries)")
        lines.append("cache_failures=\(cacheFailures)")
        lines.append("provider_health:")
        if providerHealth.isEmpty {
            lines.append("  (none)")
        } else {
            for line in providerHealth {
                lines.append("  \(line.provider)=\(line.category.displayName):\(line.count)")
            }
        }
        lines.append("recent_error_categories=\(recentErrorCategories.joined(separator: ","))")
        lines.append("notes=best-effort public data; personal use only; not investment advice")
        return PrivacyRedactor.redact(lines.joined(separator: "\n"))
    }
}

actor DiagnosticEventStore {
    static let shared = DiagnosticEventStore()

    private struct Key: Hashable {
        let provider: String
        let category: DiagnosticErrorCategory
    }

    private var counts: [Key: Int] = [:]
    private var recent: [DiagnosticErrorCategory] = []
    private let recentLimit = 20

    func record(provider: String, category: DiagnosticErrorCategory) {
        let safeProvider = PrivacyRedactor.redact(provider)
        let key = Key(provider: safeProvider, category: category)
        counts[key, default: 0] += 1
        recent.append(category)
        if recent.count > recentLimit {
            recent.removeFirst(recent.count - recentLimit)
        }
    }

    func record(error: Error, provider: String) {
        record(provider: provider, category: .categorize(error))
    }

    func providerHealth() -> [ProviderHealthLine] {
        counts
            .map { ProviderHealthLine(provider: $0.key.provider, category: $0.key.category, count: $0.value) }
            .sorted {
                if $0.provider == $1.provider { return $0.category.rawValue < $1.category.rawValue }
                return $0.provider < $1.provider
            }
    }

    func recentCategories() -> [String] {
        recent.map(\.displayName)
    }

    func resetForTests() {
        counts.removeAll()
        recent.removeAll()
    }
}

enum DiagnosticReportBuilder {
    static func make(
        appVersion: String,
        buildNumber: String,
        dataSourceMode: String,
        cacheEntries: Int,
        cacheFailures: Int,
        generatedAt: Date = Date()
    ) async -> DiagnosticReport {
        let health = await DiagnosticEventStore.shared.providerHealth()
        let recent = await DiagnosticEventStore.shared.recentCategories()
        return DiagnosticReport(
            generatedAt: generatedAt,
            appVersion: appVersion,
            buildNumber: buildNumber,
            dataSourceMode: dataSourceMode,
            cacheEntries: cacheEntries,
            cacheFailures: cacheFailures,
            providerHealth: health,
            recentErrorCategories: recent
        )
    }

    @MainActor
    static func makeFromApp(settings: AppSettings) async -> DiagnosticReport {
        let counts = await ResponseCache.shared.diagnosticCounts()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return await make(
            appVersion: version,
            buildNumber: build,
            dataSourceMode: settings.dataSourceKind.rawValue,
            cacheEntries: counts.entries,
            cacheFailures: counts.failures
        )
    }
}
