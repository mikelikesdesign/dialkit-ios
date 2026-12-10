import XCTest
@testable import DialKitSaveCore

final class SaveKeyTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("dialkit-save-key-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testCreatesAPrivateKeyOnceAndReusesIt() throws {
        let first = try SaveKey.loadOrCreate(root: root)
        XCTAssertTrue(SaveKey.isWellFormed(first))
        let attributes = try FileManager.default.attributesOfItem(atPath: SaveKey.url(root: root).path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertEqual(try SaveKey.loadOrCreate(root: root), first)
        XCTAssertNotEqual(try SaveKey.generate(), first)
    }

    func testKeepsTheKeyOutOfGitWithoutAProjectGitignore() throws {
        _ = try SaveKey.loadOrCreate(root: root)
        let ignore = root.appendingPathComponent(".dialkit/.gitignore")
        XCTAssertEqual(try String(contentsOf: ignore, encoding: .utf8), "*\n")
    }

    func testAddsTheFolderToAnExistingGitignoreOnce() throws {
        let ignore = root.appendingPathComponent(".gitignore")
        try "build/".write(to: ignore, atomically: true, encoding: .utf8)
        _ = try SaveKey.loadOrCreate(root: root)
        _ = try SaveKey.loadOrCreate(root: root)
        XCTAssertEqual(try String(contentsOf: ignore, encoding: .utf8), "build/\n.dialkit/\n")
    }

    func testMatchingKeyIsAllowedFromTheNetwork() {
        XCTAssertTrue(SaveKey.allows("abc123", expected: "abc123", fromLoopback: false))
    }

    func testWrongKeyIsRefusedFromTheNetwork() {
        XCTAssertFalse(SaveKey.allows("abc124", expected: "abc123", fromLoopback: false))
        XCTAssertFalse(SaveKey.allows("abc12", expected: "abc123", fromLoopback: false))
        XCTAssertFalse(SaveKey.allows("abc1234", expected: "abc123", fromLoopback: false))
        XCTAssertFalse(SaveKey.allows("", expected: "abc123", fromLoopback: false))
    }

    func testMissingKeyIsRefusedFromTheNetwork() {
        XCTAssertFalse(SaveKey.allows(nil, expected: "abc123", fromLoopback: false))
    }

    func testLoopbackNeedsNoKey() {
        XCTAssertTrue(SaveKey.allows(nil, expected: "abc123", fromLoopback: true))
        XCTAssertTrue(SaveKey.allows("wrong", expected: "abc123", fromLoopback: true))
    }

    func testRequestCarriesTheKey() throws {
        let data = Data(#"{"v":1,"op":"hello","key":"abc"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(SaveRequest.self, from: data).key, "abc")
        XCTAssertNil(try JSONDecoder().decode(SaveRequest.self, from: Data(#"{"op":"hello"}"#.utf8)).key)
    }
}
