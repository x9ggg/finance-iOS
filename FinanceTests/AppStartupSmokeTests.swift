import SwiftUI
import XCTest
@testable import Finance

@MainActor
final class AppStartupSmokeTests: XCTestCase {
    func testRootApplicationViewCanBeHosted() {
        let startedAt = ContinuousClock.now
        let paperStorageURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("startup-smoke-paper-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: paperStorageURL) }

        let root = RootTabView()
            .environmentObject(AppSettings())
            .environmentObject(WatchlistStore())
            .environmentObject(PaperTradingAccount(storageURL: paperStorageURL))
            .environmentObject(AgentSettingsStore())

        let host = UIHostingController(rootView: root)
        host.loadViewIfNeeded()

        XCTAssertNotNil(host.view, "The application root should construct without crashing")
        XCTAssertLessThan(
            startedAt.duration(to: .now),
            .seconds(1),
            "The interactive shell must not wait for market data"
        )
    }
}
