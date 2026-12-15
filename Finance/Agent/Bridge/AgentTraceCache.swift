import Foundation

enum AgentTraceCache {
    static func clearAll() {
        let root = AgentCorePaths.cacheRoot
        try? FileManager.default.removeItem(at: root)
    }
}

enum AgentCacheMaintenance {
    static func clearUserCaches() async {
        await MainActor.run {
            AgentSessionRetentionStore.shared.clearAll()
        }
        clearAll()
    }

    static func clearAll() {
        AgentTraceCache.clearAll()
    }
}
