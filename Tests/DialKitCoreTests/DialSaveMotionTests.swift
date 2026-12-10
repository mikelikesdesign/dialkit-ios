import XCTest
import CoreGraphics
@testable import DialKitCore

final class DialSaveMotionTests: XCTestCase {
    /// point → vertex(11,17) + t + R(angle)(point − vertex), as the CSS transform does.
    private func arm(_ x: Double, _ y: Double, tx: Double, ty: Double, degrees: Double) -> (Double, Double) {
        let a = degrees * .pi / 180
        let dx = x - 11, dy = y - 17
        return (11 + tx + dx * cos(a) - dy * sin(a), 17 + ty + dx * sin(a) + dy * cos(a))
    }

    func testSavingPoseDrawsTheTwoLinesWebDescribes() {
        let p = DialSaveIconPose.rest(.saving)
        // Top line 9,13 → 15,13.
        let topStart = arm(11, 17, tx: p.longX, ty: p.longY, degrees: p.longAngle)
        let topEnd = arm(15, 12.5, tx: p.longX, ty: p.longY, degrees: p.longAngle)
        XCTAssertEqual(topStart.0, 9, accuracy: 0.02); XCTAssertEqual(topStart.1, 13, accuracy: 0.02)
        XCTAssertEqual(topEnd.0, 15, accuracy: 0.05); XCTAssertEqual(topEnd.1, 13, accuracy: 0.05)
        // Bottom line 12.5,16.5 → 9,16.5 (it runs right to left).
        let bottomStart = arm(11, 17, tx: p.shortX, ty: p.shortY, degrees: p.shortAngle)
        let bottomEnd = arm(8.5, 14.5, tx: p.shortX, ty: p.shortY, degrees: p.shortAngle)
        XCTAssertEqual(bottomStart.0, 12.54, accuracy: 0.02); XCTAssertEqual(bottomStart.1, 16.5, accuracy: 0.02)
        XCTAssertEqual(bottomEnd.0, 9, accuracy: 0.05); XCTAssertEqual(bottomEnd.1, 16.5, accuracy: 0.05)
    }

    func testDashOffsetTrims() {
        XCTAssertEqual(DialSaveIconPose.trim(offset: 0).from, 0)
        XCTAssertEqual(DialSaveIconPose.trim(offset: 0).to, 1)
        XCTAssertEqual(DialSaveIconPose.trim(offset: 0.413).to, 0.587, accuracy: 1e-9)   // idle's short long arm
        XCTAssertEqual(DialSaveIconPose.trim(offset: -0.25).from, 0.25, accuracy: 1e-9)  // retracting into the end
        XCTAssertEqual(DialSaveIconPose.trim(offset: 1.01).to, 0)                        // gone into the start
        XCTAssertEqual(DialSaveIconPose.trim(offset: -1.01).from, 0)
        XCTAssertEqual(DialSaveIconPose.trim(offset: -1.01).to, 0)
    }

    func testEasings() {
        let standard = DialEasing.standard
        XCTAssertEqual(standard(0), 0); XCTAssertEqual(standard(1), 1)
        XCTAssertGreaterThan(standard(0.5), 0.85)          // fast start, long settle
        XCTAssertLessThan(DialEasing.accelerate(0.5), 0.3) // slow start
        // The spring overshoots by about 5% and lands on 1.
        let peak = stride(from: 0.0, through: 1.0, by: 0.01).map { DialEasing.armSpring($0) }.max()!
        XCTAssertEqual(peak, 1.046, accuracy: 0.001)
        XCTAssertEqual(DialEasing.armSpring(1), 1)
    }

    func testSavingTimeline() {
        let m = DialSaveIconMotion(state: .saving, from: .rest(.idle))
        // 0ms: still the arrow; the dip peaks at 1.5px at 134ms and is gone by 420ms.
        XCTAssertEqual(m.pose(at: 0).longAngle, 3.37, accuracy: 1e-9)
        XCTAssertEqual(m.pose(at: 0.1344).dipY, 1.5, accuracy: 1e-6)
        XCTAssertEqual(m.pose(at: 0.42).dipY, 0, accuracy: 1e-9)
        // The arms wait 90ms, then turn.
        XCTAssertEqual(m.pose(at: 0.09).longAngle, 3.37, accuracy: 1e-9)
        XCTAssertGreaterThan(m.pose(at: 0.2).longAngle, 10)
        // The stem has sunk and gone by 160ms.
        XCTAssertEqual(m.pose(at: 0.16).stemOpacity, 0)
        // Settled into two lines before the loop starts at 640ms.
        let settled = m.pose(at: 0.639)
        XCTAssertEqual(settled.longAngle, 48.37, accuracy: 0.01)
        XCTAssertEqual(settled.longOffset, 0, accuracy: 1e-9)
        // Loop: the top line has wiped out to the right at 16% of 1300ms...
        XCTAssertEqual(m.pose(at: 0.64 + 0.208).longOffset, -1.01, accuracy: 1e-6)
        // ...the bottom one has gone at 22%...
        XCTAssertEqual(m.pose(at: 0.64 + 0.286).shortOffset, 1.01, accuracy: 1e-6)
        // ...and both are typed back in by 1630ms (web's SAVE_MIN_MS lines up with this).
        XCTAssertEqual(m.pose(at: 1.63).longOffset, 0, accuracy: 1e-9)
        XCTAssertEqual(m.pose(at: 1.63).shortOffset, 0, accuracy: 1e-9)
        // It loops.
        XCTAssertEqual(m.pose(at: 0.64 + 0.208 + 1.3).longOffset, -1.01, accuracy: 1e-6)
    }

    func testSavedStartsFromWhereTheLoopWasAndPops() {
        let saving = DialSaveIconMotion(state: .saving, from: .rest(.idle))
        let midLoop = saving.pose(at: 0.64 + 0.1)   // top line half wiped
        XCTAssertNotEqual(midLoop.longOffset, 0)
        let saved = DialSaveIconMotion(state: .saved, from: midLoop)
        // No jump: at the moment of change the pose is the one the loop had.
        XCTAssertEqual(saved.pose(at: 0).longOffset, midLoop.longOffset, accuracy: 1e-9)
        XCTAssertEqual(saved.pose(at: 0).longAngle, midLoop.longAngle, accuracy: 1e-9)
        // The short arm waits 40ms.
        XCTAssertEqual(saved.pose(at: 0.039).shortAngle, -45, accuracy: 1e-9)
        // The page pops to 1.09 at 160 + 167ms, and is back to 1 at 600ms.
        XCTAssertEqual(saved.pose(at: 0.1).popScale, 1)
        XCTAssertEqual(saved.pose(at: 0.16 + 0.1672).popScale, 1.09, accuracy: 1e-6)
        XCTAssertEqual(saved.pose(at: 0.6).popScale, 1, accuracy: 1e-9)
        XCTAssertEqual(saved.pose(at: 1), .rest(.saved))
    }

    func testReduceMotionGoesStraightToRest() {
        let m = DialSaveIconMotion(state: .saving, from: .rest(.idle), reduceMotion: true)
        XCTAssertEqual(m.pose(at: 0), .rest(.saving))
        XCTAssertEqual(m.pose(at: 1.0), .rest(.saving))   // no loop
    }

    func testBackToIdleRedrawsTheArrow() {
        let m = DialSaveIconMotion(state: .idle, from: .rest(.saved))
        XCTAssertEqual(m.pose(at: 0.1).stemOpacity, 0)   // the stem waits 140ms
        XCTAssertEqual(m.pose(at: 0.14).stemOpacity, 1)
        XCTAssertEqual(m.pose(at: DialSaveIconMotion.settleTime), .rest(.idle))
    }

    private func chars(_ s: String) -> [String] { s.map { String($0) } }

    func testMorphKeepsSharedLetters() {
        // "Save changes" → "Saving…": keeps "Sav", doesn't borrow the n and g of "changes".
        XCTAssertEqual(DialMorph.match(chars("Save changes"), chars("Saving…")), [0, 1, 2, -1, -1, -1, -1])
        XCTAssertEqual(DialMorph.match(chars("Saving…"), chars("Saved")), [0, 1, 2, -1, -1])
        // "Saved" → "Save changes": "Save" is kept.
        XCTAssertEqual(Array(DialMorph.match(chars("Saved"), chars("Save changes")).prefix(4)), [0, 1, 2, 3])
        // Unchanged words stay whole.
        XCTAssertEqual(DialMorph.match(chars("Saved 2 of 3"), chars("Saved")), [0, 1, 2, 3, 4])
    }
}
