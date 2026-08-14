import Foundation

enum AgentTraceCache {
    static func clearAll() {
        let root = AgentCorePaths.cacheRoot
        try? FileManager.default.removeItem(at: root)
    }
}

enum AgentCacheMaintenance {
    static func clearUserCaches() async {
        clearAll()
        await AgentAnalysisResultCache.shared.removeAll()
    }

    static func clearAll() {
        AgentTraceCache.clearAll()
    }
}
