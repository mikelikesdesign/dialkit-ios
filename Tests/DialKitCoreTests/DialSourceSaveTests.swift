import XCTest
@testable import DialKitCore

@MainActor
final class DialSourceSaveTests: XCTestCase {
    struct Model: Codable, Equatable {
        var radius = 24.0
        var title = "Card"
        var spring: DialSpring = .default
    }

    override func setUp() {
        super.setUp()
        DialStore.shared.resetForTesting()
    }

    func testRecordsWhereThePanelWasCreated() {
        let line = #line + 1
        let state = DialPanelState(name: "Card", initial: Model(), controls: [])
        XCTAssertEqual(state.sourceSite.file, #filePath)
        XCTAssertEqual(state.sourceSite.line, line)
        XCTAssertTrue(state.modelTypeName.hasSuffix("DialSourceSaveTests.Model"), state.modelTypeName)
    }

    func testEditsListOnlyChangedTopLevelValues() {
        let state = DialPanelState(name: "Card", initial: Model(), controls: [])
        XCTAssertTrue(state.sourceEdits().isEmpty)

        state.values.radius = 18
        state.values.spring = .time(duration: 0.5, bounce: 0.1)
        let edits = state.sourceEdits()
        XCTAssertEqual(edits.map(\.key), ["radius", "spring"])
        XCTAssertEqual(edits.first?.old, .number(24))
        XCTAssertEqual(edits.first?.new, .number(18))
    }

    func testSavedValuesStopCountingAsChanges() {
        let state = DialPanelState(name: "Card", initial: Model(), controls: [])
        state.values.radius = 18
        state.values.title = "New"

        let edits = state.sourceEdits()
        state.markSourceSaved(edits.filter { $0.key == "radius" })
        XCTAssertEqual(state.sourceEdits().map(\.key), ["title"])

        state.markSourceSaved(state.sourceEdits())
        XCTAssertTrue(state.sourceEdits().isEmpty)
        XCTAssertFalse(state.hasSourceChanges)
    }

    func testAnEditDuringASaveStaysUnsaved() {
        let state = DialPanelState(name: "Card", initial: Model(), controls: [])
        state.values.radius = 18
        let sent = state.sourceEdits()
        state.values.radius = 22          // moved while "Saving…" was showing
        state.markSourceSaved(sent)
        XCTAssertEqual(state.sourceEdits().first?.old, .number(18))
        XCTAssertEqual(state.sourceEdits().first?.new, .number(22))
    }

    func testRepeatedConfigureKeepsSavedValues() {
        let state = DialPanelState(name: "Card", initial: Model(), controls: [])
        state.values.radius = 18
        state.markSourceSaved(state.sourceEdits())
        state.configure(initial: Model(), controls: [])
        XCTAssertFalse(state.hasSourceChanges)
    }

    func testStoreBoxExposesSaveDetails() {
        let state = DialPanelState(name: "Card", initial: Model(), controls: [])
        let box = DialStore.shared.panels.first
        state.values.radius = 10
        XCTAssertEqual(box?.sourceEdits.map(\.key), ["radius"])
        XCTAssertEqual(box?.sourceSite, state.sourceSite)
        XCTAssertTrue(box?.modelTypeName.hasSuffix(".Model") == true)
    }

    func testCopyPromptCanBeLimitedToSkippedKeys() {
        let state = DialPanelState(name: "Card", initial: Model(), controls: [])
        state.values.radius = 12
        let text = state.copyInstructionText(keys: ["radius"])
        XCTAssertTrue(text.contains("\"radius\" : 12"), text)
        XCTAssertFalse(text.contains("title"), text)
        XCTAssertTrue(state.copyInstructionText().contains("title"))
    }
}
