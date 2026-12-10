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

    func testConstantTimeCompare() {
        XCTAssertTrue(SaveKey.constantTimeEqual("abc123", "abc123"))
        XCTAssertFalse(SaveKey.constantTimeEqual("abc124", "abc123"))
        XCTAssertFalse(SaveKey.constantTimeEqual("abc12", "abc123"))
    }
}
