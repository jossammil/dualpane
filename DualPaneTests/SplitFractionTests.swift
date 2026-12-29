import XCTest
@testable import DualPane

final class SplitFractionTests: XCTestCase {
    func testUsesAbsoluteLimitsWithoutGeometry() {
        XCTAssertEqual(SplitFraction.clamped(-1), 0.15)
        XCTAssertEqual(SplitFraction.clamped(2), 0.85)
        XCTAssertEqual(SplitFraction.clamped(0.4), 0.4)
    }

    func testUsesMinimumPaneLengthWhenSpaceAllows() {
        XCTAssertEqual(
            SplitFraction.clamped(0.1, availableLength: 400, minimumPaneLength: 120),
            0.3,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            SplitFraction.clamped(0.9, availableLength: 400, minimumPaneLength: 120),
            0.7,
            accuracy: 0.0001
        )
    }

    func testFallsBackToEqualSplitInVerySmallSpace() {
        XCTAssertEqual(
            SplitFraction.clamped(0.2, availableLength: 180, minimumPaneLength: 120),
            0.5
        )
    }
}
