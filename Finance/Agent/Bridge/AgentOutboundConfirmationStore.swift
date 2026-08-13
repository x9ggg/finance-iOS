import Foundation

enum AgentOutboundConfirmationStore {
    static let defaultsKey = "finance.agent.outbound.confirmed"

#if DEBUG
    private static let applyUITestReset: Void = {
        if ProcessInfo.processInfo.environment["UITEST_AGENT_FIXTURES"] == "1" {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        }
    }()
#endif

    static func hasConfirmed(defaults: UserDefaults = .standard) -> Bool {
#if DEBUG
        if defaults === UserDefaults.standard {
            _ = applyUITestReset
        }
#endif
        return defaults.bool(forKey: defaultsKey)
    }

    static func markConfirmed(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: defaultsKey)
    }

    static func reset(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}
