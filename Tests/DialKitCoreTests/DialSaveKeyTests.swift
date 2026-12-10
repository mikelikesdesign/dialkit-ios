import XCTest
@testable import DialKitCore

final class DialSaveKeyTests: XCTestCase {
    func testPrefersTheBundledFileAndTrimsIt() {
        XCTAssertEqual(dialSaveKey(bundledFile: "abc\n", infoValue: "plist"), "abc")
    }

    func testFallsBackToInfoPlist() {
        XCTAssertEqual(dialSaveKey(bundledFile: nil, infoValue: " plist "), "plist")
        XCTAssertEqual(dialSaveKey(bundledFile: "\n", infoValue: "plist"), "plist")
    }

    func testNoKeyWhenNeitherHasOne() {
        XCTAssertNil(dialSaveKey(bundledFile: nil, infoValue: nil))
        XCTAssertNil(dialSaveKey(bundledFile: "", infoValue: "  "))
    }

    func testRequestSendsTheKeyAndOmitsItWhenMissing() throws {
        let withKey = try JSONEncoder().encode(DialSourceRequest(op: "hello", key: "abc"))
        let object = try JSONSerialization.jsonObject(with: withKey) as? [String: Any]
        XCTAssertEqual(object?["key"] as? String, "abc")

        let withoutKey = try JSONEncoder().encode(DialSourceRequest(op: "hello"))
        let bare = try JSONSerialization.jsonObject(with: withoutKey) as? [String: Any]
        XCTAssertNil(bare?["key"])
    }

    func testWrongKeyReplyMatchesTheHelper() throws {
        let reply = try JSONDecoder().decode(DialSourceReply.self, from: Data(#"{"error":"key"}"#.utf8))
        XCTAssertEqual(reply.error, DialSourceReply.wrongKey)
    }
}
