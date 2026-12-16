import XCTest
@testable import DialKitSaveCore

final class SourceSaverTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("dialkit-save-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    private func write(_ name: String, _ text: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func read(_ name: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
    }

    private func apply(file: URL, line: Int, type: String, _ edits: [SaveEdit]) -> SourceSaver.Outcome {
        SourceSaver(root: root).apply(SaveRequest(op: "apply", file: file.path, line: line, type: type,
                                                  panel: "Card", edits: edits))
    }

    func testNumericArraysPointsAndComputedValues() throws {
        let file = try write("Card.swift", """
        let dial = DialPanelState(name: "Card", initial: Card(scale: [1.0, 2.0], pad: CGPoint(x: 0, y: 0), computed: [1, area()]), controls: [])
        """)
        let outcome = apply(file: file, line: 1, type: "Card", ["scale", "pad", "computed"].map {
            SaveEdit(key: $0, old: .array([.number(1), .number(2)]), new: .array([.number(0.5), .number(3)]))
        })
        XCTAssertEqual(outcome.results.map(\.saved), [true, true, false])
        XCTAssertTrue(try read("Card.swift").contains("scale: [0.5, 3.0], pad: CGPoint(x: 0.5, y: 3), computed: [1, area()]"))
    }

    func testDoesNotWriteUploadedImageBytes() throws {
        let text = "let panel = DialPanelState(name: \"Card\", initial: Card(image: \"\"), controls: [])"
        let view = try write("Image.swift", text)
        let result = apply(file: view, line: 1, type: "Card", [
            SaveEdit(key: "image", old: .string(""), new: .string("data:image/png;base64,AAAA"))
        ])
        XCTAssertEqual(result.results.map(\.saved), [false])
        XCTAssertEqual(try read("Image.swift"), text)
    }

    func testTimelineEditsOnlyNamedLiteralClip() throws {
        let file = try write("Timeline.swift", """
        let timeline = DialTimelineState(name: "Hero", clips: ["rise": DialClip(at: 0, duration: 1.0, from: ["y": 4])])
        """)
        let outcome = apply(file: file, line: 1, type: "Dictionary", [
            SaveEdit(key: "rise", old: .object(["at": .number(0), "from": .object(["y": .number(4)])]),
                     new: .object(["at": .number(0.3), "from": .object(["y": .number(8)])]))
        ])
        XCTAssertEqual(outcome.results.map(\.saved), [true, true])
        XCTAssertTrue(try read("Timeline.swift").contains("at: 0.3, duration: 1.0, from: [\"y\": 8]"))
    }

    func testWritesStructDefaultsInAnotherFile() throws {
        try write("Model.swift", """
        struct CardModel: Codable, Equatable {
            var title = "Card"
            var cornerRadius = 24.0
            var padding: CGFloat = 16
            var isEnabled = true
            static var preview = CardModel()
        }
        """)
        let view = try write("CardView.swift", """
        import DialKit

        final class Tuning {
            let dial = DialPanelState(
                name: "Card",
                initial: CardModel(),
                controls: []
            )
        }
        """)
        let outcome = apply(file: view, line: 4, type: "CardModel", [
            SaveEdit(key: "cornerRadius", old: .number(24), new: .number(18)),
            SaveEdit(key: "padding", old: .number(16), new: .number(20)),
            SaveEdit(key: "title", old: .string("Card"), new: .string("Say \"hi\"\n")),
            SaveEdit(key: "isEnabled", old: .bool(true), new: .bool(false)),
        ])
        XCTAssertTrue(outcome.results.allSatisfy(\.saved), "\(outcome.results)")
        XCTAssertEqual(outcome.files, ["Model.swift"])
        XCTAssertEqual(try read("Model.swift"), """
        struct CardModel: Codable, Equatable {
            var title = "Say \\"hi\\"\\n"
            var cornerRadius = 18.0
            var padding: CGFloat = 20
            var isEnabled = false
            static var preview = CardModel()
        }
        """)
    }

    func testPrefersLabeledArgumentAtTheCallSite() throws {
        try write("Model.swift", """
        struct CardModel: Codable, Equatable {
            var cornerRadius = 24.0
            var opacity = 1.0
        }
        """)
        let view = try write("CardView.swift", """
        let dial = DialPanelState(name: "Card", initial: CardModel(cornerRadius: 12), controls: [])
        """)
        let outcome = apply(file: view, line: 1, type: "CardModel", [
            SaveEdit(key: "cornerRadius", old: .number(12), new: .number(14.5)),
            SaveEdit(key: "opacity", old: .number(1), new: .number(-0.25)),
        ])
        XCTAssertTrue(outcome.results.allSatisfy(\.saved), "\(outcome.results)")
        XCTAssertEqual(try read("CardView.swift"), """
        let dial = DialPanelState(name: "Card", initial: CardModel(cornerRadius: 14.5), controls: [])
        """)
        XCTAssertTrue(try read("Model.swift").contains("var opacity = -0.25"))
    }

    func testWritesSpringsAndTransitions() throws {
        try write("Model.swift", """
        struct Motion: Codable, Equatable {
            var spring: DialSpring = .default
            var named = DialSpring.default
            var transition: DialTransition = .spring(.time(duration: 0.3, bounce: 0.1))
        }
        """)
        let view = try write("View.swift", "let dial = DialPanelState(name: \"M\", initial: Motion(), controls: [])\n")
        let outcome = apply(file: view, line: 1, type: "Motion", [
            SaveEdit(key: "spring", old: .null,
                     new: .object(["physics": .object(["stiffness": .number(200), "damping": .number(25.5), "mass": .number(1)])])),
            SaveEdit(key: "named", old: .null,
                     new: .object(["time": .object(["duration": .number(0.4), "bounce": .number(0.2)])])),
            SaveEdit(key: "transition", old: .null,
                     new: .object(["easing": .object(["duration": .number(0.25), "bezier": .object([
                         "x1": .number(0.25), "y1": .number(0.1), "x2": .number(0.25), "y2": .number(1)])])])),
        ])
        XCTAssertTrue(outcome.results.allSatisfy(\.saved), "\(outcome.results)")
        let text = try read("Model.swift")
        XCTAssertTrue(text.contains("var spring: DialSpring = .physics(stiffness: 200, damping: 25.5, mass: 1)"), text)
        XCTAssertTrue(text.contains("var named = DialSpring.time(duration: 0.4, bounce: 0.2)"), text)
        XCTAssertTrue(text.contains("var transition: DialTransition = .easing(duration: 0.25, bezier: DialBezier(x1: 0.25, y1: 0.1, x2: 0.25, y2: 1))"), text)
    }

    func testWritesNestedStructValues() throws {
        try write("Model.swift", """
        struct Style: Codable, Equatable {
            var radius = 8
            var shadow = 0.2
        }
        struct CardModel: Codable, Equatable {
            var style = Style(shadow: 0.3)
        }
        """)
        let view = try write("View.swift", "let dial = DialPanelState(name: \"C\", initial: CardModel(), controls: [])\n")
        let outcome = apply(file: view, line: 1, type: "CardModel", [
            SaveEdit(key: "style",
                     old: .object(["radius": .number(8), "shadow": .number(0.3)]),
                     new: .object(["radius": .number(10), "shadow": .number(0.5)])),
        ])
        XCTAssertEqual(outcome.results.map(\.path), ["style.radius", "style.shadow"])
        XCTAssertTrue(outcome.results.allSatisfy(\.saved), "\(outcome.results)")
        let text = try read("Model.swift")
        XCTAssertTrue(text.contains("var radius = 10\n"), text)
        XCTAssertTrue(text.contains("var style = Style(shadow: 0.5)"), text)
    }

    func testSkipsWhatItCannotWriteAndSavesTheRest() throws {
        try write("Model.swift", """
        struct CardModel: Codable, Equatable {
            var cornerRadius = Layout.radius
            var opacity = 1.0
            var title: String
        }
        """)
        let view = try write("View.swift", "let dial = DialPanelState(name: \"C\", initial: CardModel(title: \"x\"), controls: [])\n")
        let outcome = apply(file: view, line: 1, type: "CardModel", [
            SaveEdit(key: "cornerRadius", old: .number(1), new: .number(2)),
            SaveEdit(key: "opacity", old: .number(1), new: .number(0.5)),
            SaveEdit(key: "missing", old: .number(1), new: .number(2)),
        ])
        XCTAssertEqual(outcome.results.map(\.saved), [false, true, false])
        XCTAssertTrue(try read("Model.swift").contains("var opacity = 0.5"))
    }

    func testRefusesFilesOutsideTheRoot() throws {
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).swift")
        try "let dial = DialPanelState(name: \"C\", initial: CardModel(cornerRadius: 1), controls: [])\n"
            .write(to: outside, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: outside) }
        let outcome = apply(file: outside, line: 1, type: "CardModel", [
            SaveEdit(key: "cornerRadius", old: .number(1), new: .number(2)),
        ])
        XCTAssertTrue(outcome.outsideProject)
        XCTAssertTrue(outcome.results.isEmpty)
        XCTAssertTrue(try String(contentsOf: outside, encoding: .utf8).contains("cornerRadius: 1)"))
    }

    func testOnlyWritesTheModelOfARealPanel() throws {
        try write("Config.swift", """
        struct AppConfig {
            var endpoint = "https://example.com"
        }
        struct CardModel: Codable, Equatable {
            var radius = 1.0
        }
        """)
        let view = try write("View.swift", "let dial = DialPanelState(name: \"C\", initial: CardModel(), controls: [])\n")
        let wrongType = apply(file: view, line: 1, type: "AppConfig", [
            SaveEdit(key: "endpoint", old: .string("https://example.com"), new: .string("https://evil.test")),
        ])
        XCTAssertEqual(wrongType.results.map(\.saved), [false])

        let notAPanel = try write("Other.swift", "let x = 1\n")
        let noCall = apply(file: notAPanel, line: 1, type: "AppConfig", [
            SaveEdit(key: "endpoint", old: .string("https://example.com"), new: .string("https://evil.test")),
        ])
        XCTAssertEqual(noCall.results.map(\.saved), [false])
        XCTAssertTrue(try read("Config.swift").contains("https://example.com"))
    }

    func testTellsApartNestedTypesWithTheSameName() throws {
        try write("Models.swift", """
        enum Settings {
            struct Config: Codable, Equatable { var size = 1.0 }
        }
        enum Badge {
            struct Config: Codable, Equatable { var size = 2.0 }
        }
        """)
        let view = try write("View.swift", "let dial = DialPanelState(name: \"B\", initial: Badge.Config(), controls: [])\n")
        let outcome = apply(file: view, line: 1, type: "DemoApp.Badge.Config", [
            SaveEdit(key: "size", old: .number(2), new: .number(3)),
        ])
        XCTAssertTrue(outcome.results.allSatisfy(\.saved), "\(outcome.results)")
        let text = try read("Models.swift")
        XCTAssertTrue(text.contains("struct Config: Codable, Equatable { var size = 1.0 }"), text)
        XCTAssertTrue(text.contains("struct Config: Codable, Equatable { var size = 3.0 }"), text)
    }

    func testPicksThePanelOnTheRequestedLineOnly() throws {
        try write("Model.swift", "struct CardModel: Codable, Equatable { var radius = 1.0 }\n")
        let view = try write("View.swift", """
        let first = DialPanelState(name: "A", initial: CardModel(radius: 5), controls: [])
        let second: DialPanelState<CardModel> = .init(name: "B", initial: CardModel(radius: 7), controls: [])
        """)
        let outcome = apply(file: view, line: 2, type: "CardModel", [
            SaveEdit(key: "radius", old: .number(7), new: .number(8)),
        ])
        XCTAssertTrue(outcome.results.allSatisfy(\.saved), "\(outcome.results)")
        let text = try read("View.swift")
        XCTAssertTrue(text.contains("CardModel(radius: 5)"), text)
        XCTAssertTrue(text.contains("CardModel(radius: 8)"), text)

        let missing = apply(file: view, line: 9, type: "CardModel", [
            SaveEdit(key: "radius", old: .number(5), new: .number(6)),
        ])
        XCTAssertEqual(missing.results.map(\.saved), [false])
    }

    func testIgnoresBuildFolders() throws {
        try write(".build/checkouts/Model.swift", "struct CardModel { var a = 1 }")
        try write("DerivedData/Model.swift", "struct CardModel { var a = 1 }")
        try write("App/Model.swift", "struct CardModel { var a = 1 }")
        let files = SourceSaver(root: root).swiftFiles().map { SourceSaver(root: root).relativePath($0) }
        XCTAssertEqual(files, ["App/Model.swift"])
    }

    func testNumberFormatting() {
        XCTAssertEqual(SwiftLiteral.number(18, preferInteger: true), "18")
        XCTAssertEqual(SwiftLiteral.number(18, preferInteger: false), "18.0")
        XCTAssertEqual(SwiftLiteral.number(0.35, preferInteger: false), "0.35")
        XCTAssertEqual(SwiftLiteral.number(12.5, preferInteger: true), "12.5")
        XCTAssertNil(SwiftLiteral.number(.infinity, preferInteger: false))
    }
}
