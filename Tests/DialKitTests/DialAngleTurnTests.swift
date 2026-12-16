import XCTest
@testable import DialKit

final class DialAngleTurnTests: XCTestCase {
    private func point(_ degrees: Double, radius: Double = 120) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(x: radius * sin(radians), y: -radius * cos(radians))
    }

    func testGrabsAtAnyBearingAndWrapsBothWays() {
        var turn = DialAngleTurn(degrees: 355, step: 1, offset: point(142))
        XCTAssertEqual(turn.move(to: point(142, radius: 300)), 355)
        XCTAssertEqual(turn.move(to: point(150)), 3)
        XCTAssertEqual(turn.move(to: point(145)), 358)
    }

    func testCrossingTwelveOClockKeepsFractionalSteps() {
        var turn = DialAngleTurn(degrees: 53, step: 0.5, offset: point(359.8))
        XCTAssertEqual(turn.move(to: point(359.9)), 53)
        XCTAssertEqual(turn.move(to: point(0)), 53)
        XCTAssertEqual(turn.move(to: point(0.1)), 53.5)
    }

    func testPassingThroughCenterReanchorsWithoutFlipping() {
        var turn = DialAngleTurn(degrees: 53, step: 1, offset: point(15))
        XCTAssertNil(turn.move(to: .zero))
        XCTAssertNil(turn.move(to: point(195)))
        XCTAssertEqual(turn.move(to: point(199)), 57)
        XCTAssertNil(turn.move(to: point(19)))
        XCTAssertEqual(turn.move(to: point(15)), 53)
    }
}
