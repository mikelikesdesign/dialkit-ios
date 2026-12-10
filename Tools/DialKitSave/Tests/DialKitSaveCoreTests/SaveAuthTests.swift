import XCTest
@testable import DialKitSaveCore

final class SaveAuthTests: XCTestCase {
    private let key = String(repeating: "ab", count: 32)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func signedLine(key: String? = nil, ts: Double? = nil, nonce: String = UUID().uuidString,
                            op: String = "apply") throws -> Data {
        let request = SaveRequest(op: op, ts: ts ?? now.timeIntervalSince1970, nonce: nonce)
        return try JSONEncoder().encode(SaveAuth.sign(request, key: key ?? self.key))
    }

    private func verdict(_ line: Data, loopback: Bool = false, nonces: NonceCache = NonceCache()) -> String {
        switch SaveAuth.verify(line, key: key, fromLoopback: loopback, nonces: nonces, now: now) {
        case let .accept(request, signReply): return "accept \(request.op) signed=\(signReply)"
        case .refuse: return "refuse"
        case .unreadable: return "unreadable"
        }
    }

    func testValidMacIsAcceptedFromTheNetworkAndTheReplyIsSigned() throws {
        XCTAssertEqual(verdict(try signedLine()), "accept apply signed=true")
    }

    func testWrongMacIsRefusedFromTheNetwork() throws {
        XCTAssertEqual(verdict(try signedLine(key: String(repeating: "cd", count: 32))), "refuse")

        var tampered = try JSONDecoder().decode(SignedMessage.self, from: try signedLine())
        tampered.body = tampered.body.replacingOccurrences(of: "apply", with: "hello")
        XCTAssertEqual(verdict(try JSONEncoder().encode(tampered)), "refuse")
    }

    func testMissingMacIsRefusedFromTheNetwork() throws {
        let plain = try JSONEncoder().encode(SaveRequest(op: "apply", ts: now.timeIntervalSince1970, nonce: UUID().uuidString))
        XCTAssertEqual(verdict(plain), "refuse")
        XCTAssertEqual(verdict(Data(#"{"body":"{\"op\":\"hello\"}","mac":""}"#.utf8)), "refuse")
    }

    func testStaleOrFutureTimestampIsRefused() throws {
        XCTAssertEqual(verdict(try signedLine(ts: now.timeIntervalSince1970 - 61)), "refuse")
        XCTAssertEqual(verdict(try signedLine(ts: now.timeIntervalSince1970 + 61)), "refuse")
        XCTAssertEqual(verdict(try signedLine(ts: now.timeIntervalSince1970 - 59)), "accept apply signed=true")
    }

    func testReplayedNonceIsRefused() throws {
        let nonces = NonceCache()
        let line = try signedLine()
        XCTAssertEqual(verdict(line, nonces: nonces), "accept apply signed=true")
        XCTAssertEqual(verdict(line, nonces: nonces), "refuse")
    }

    func testLoopbackNeedsNoMac() throws {
        let plain = try JSONEncoder().encode(SaveRequest(op: "hello"))
        XCTAssertEqual(verdict(plain, loopback: true), "accept hello signed=false")
        XCTAssertEqual(verdict(try signedLine(key: String(repeating: "cd", count: 32)), loopback: true),
                       "accept apply signed=false")
    }

    func testTheKeyIsNeverInTheMessage() throws {
        let line = String(decoding: try signedLine(), as: UTF8.self)
        XCTAssertFalse(line.contains(key))
    }

    func testMacMatchesAKnownValue() {
        // HMAC-SHA256("key", "The quick brown fox jumps over the lazy dog"), RFC test vector.
        XCTAssertEqual(SaveAuth.mac("The quick brown fox jumps over the lazy dog", key: "key"),
                       "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8")
    }

    func testNonceCacheIsBounded() {
        let cache = NonceCache(capacity: 2)
        XCTAssertTrue(cache.insert("a", now: now))
        XCTAssertTrue(cache.insert("b", now: now))
        XCTAssertFalse(cache.insert("c", now: now))
        XCTAssertTrue(cache.insert("c", now: now.addingTimeInterval(200)))
    }
}
