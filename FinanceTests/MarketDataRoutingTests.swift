import XCTest
@testable import Finance

final class MarketDataRoutingTests: XCTestCase {
    func testAutomaticAshareSnapshotRouteSelectsTencent() {
        XCTAssertEqual(
            MarketDataRouting.source(for: .sh, capability: .snapshot, mode: .automatic),
            .tencent
        )
    }
}
