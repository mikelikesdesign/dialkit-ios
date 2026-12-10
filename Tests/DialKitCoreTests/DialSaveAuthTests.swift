import XCTest
@testable import DialKitCore

final class DialSaveAuthTests: XCTestCase {
    private let key = String(repeating: "ab", count: 32)

    private func signedReply(_ reply: DialSourceReply, key: String? = nil) throws -> Data {
        let body = String(decoding: try JSONEncoder().encode(reply), as: UTF8.self)
        return try JSONEncoder().encode(DialSaveAuth.Signed(body: body, mac: DialSaveAuth.mac(body, key: key ?? self.key)))
    }

    func testSignsRequestsWithoutEverSendingTheKey() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let (line, nonce) = try DialSaveAuth.encode(DialSourceRequest(op: "apply"), key: key, now: now, nonce: "n1n1n1n1n1n1n1n1")
        XCTAssertEqual(nonce, "n1n1n1n1n1n1n1n1")
        XCTAssertFalse(String(decoding: line, as: UTF8.self).contains(key))

        let signed = try JSONDecoder().decode(DialSaveAuth.Signed.self, from: line)
        XCTAssertTrue(DialSaveAuth.isValid(mac: signed.mac, body: signed.body, key: key))
        let request = try JSONDecoder().decode(DialSourceRequest.self, from: Data(signed.body.utf8))
        XCTAssertEqual(request.op, "apply")
        XCTAssertEqual(request.ts, now.timeIntervalSince1970)
        XCTAssertEqual(request.nonce, "n1n1n1n1n1n1n1n1")
    }

    func testWithoutAKeyRequestsArePlain() throws {
        let (line, nonce) = try DialSaveAuth.encode(DialSourceRequest(op: "hello"), key: nil)
        XCTAssertNil(nonce)
        XCTAssertEqual(try JSONDecoder().decode(DialSourceRequest.self, from: line).op, "hello")
    }

    func testNoncesAreRandom() {
        XCTAssertNotEqual(DialSaveAuth.newNonce(), DialSaveAuth.newNonce())
        XCTAssertEqual(DialSaveAuth.newNonce().count, 32)
    }

    func testMacMatchesTheHelper() {
        // Same RFC test vector the helper's tests check.
        XCTAssertEqual(DialSaveAuth.mac("The quick brown fox jumps over the lazy dog", key: "key"),
                       "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8")
    }

    func testAcceptsAReplySignedWithTheKeyForThisRequest() throws {
        var reply = DialSourceReply(ok: true)
        reply.nonce = "n1"
        let decoded = try DialSaveAuth.decodeReply(try signedReply(reply), key: key, nonce: "n1", requireSigned: true)
        XCTAssertEqual(decoded.ok, true)
    }

    func testRejectsAReplyWithABadMac() throws {
        var reply = DialSourceReply(ok: true)
        reply.nonce = "n1"
        let forged = try signedReply(reply, key: String(repeating: "cd", count: 32))
        XCTAssertThrowsError(try DialSaveAuth.decodeReply(forged, key: key, nonce: "n1", requireSigned: true)) {
            XCTAssertEqual($0 as? DialSaveAuth.ReplyError, .unverified)
        }
    }

    func testRejectsAReplyForAnotherRequest() throws {
        var reply = DialSourceReply(ok: true)
        reply.nonce = "old"
        XCTAssertThrowsError(try DialSaveAuth.decodeReply(try signedReply(reply), key: key, nonce: "n1", requireSigned: true))
    }

    func testRejectsAnUnsignedReplyFromTheNetwork() throws {
        let fake = try JSONEncoder().encode(DialSourceReply(ok: true, results: []))
        XCTAssertThrowsError(try DialSaveAuth.decodeReply(fake, key: key, nonce: "n1", requireSigned: true)) {
            XCTAssertEqual($0 as? DialSaveAuth.ReplyError, .unverified)
        }
    }

    func testAcceptsTheUnsignedKeyRefusal() throws {
        let refusal = Data(#"{"error":"key"}"#.utf8)
        XCTAssertEqual(try DialSaveAuth.decodeReply(refusal, key: key, nonce: "n1", requireSigned: true).error,
                       DialSourceReply.wrongKey)
    }

    func testLoopbackRepliesMayBeUnsigned() throws {
        let plain = try JSONEncoder().encode(DialSourceReply(ok: true))
        XCTAssertEqual(try DialSaveAuth.decodeReply(plain, key: key, nonce: "n1", requireSigned: false).ok, true)
    }
}
