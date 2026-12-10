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
        XCTAssertEqual(state.modelTypeName, "Model")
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

    func testSavedKeysStopCountingAsChanges() {
        let state = DialPanelState(name: "Card", initial: Model(), controls: [])
        state.values.radius = 18
        state.values.title = "New"

        state.markSourceSaved(keys: ["radius"])
        XCTAssertEqual(state.sourceEdits().map(\.key), ["title"])

        state.markSourceSaved(keys: ["title"])
        XCTAssertTrue(state.sourceEdits().isEmpty)
    }

    func testStoreBoxExposesSaveDetails() {
        let state = DialPanelState(name: "Card", initial: Model(), controls: [])
        let box = DialStore.shared.panels.first
        state.values.radius = 10
        XCTAssertEqual(box?.sourceEdits.map(\.key), ["radius"])
        XCTAssertEqual(box?.sourceSite, state.sourceSite)
        XCTAssertEqual(box?.modelTypeName, "Model")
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
