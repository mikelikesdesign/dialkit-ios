import CryptoKit
import Foundation

/// A request or reply signed with the save key: `{"body": "<JSON>", "mac": "<hex HMAC-SHA256>"}`.
/// The key itself never goes over the network, so nobody on the Wi-Fi can learn it, and a
/// device pretending to be the helper can't make the app believe it saved.
public struct SignedMessage: Codable, Sendable {
    public var body: String
    public var mac: String

    public init(body: String, mac: String) {
        self.body = body
        self.mac = mac
    }
}

public enum SaveAuth {
    /// How far a request's time may be from this Mac's clock.
    public static let maxClockSkew: TimeInterval = 60

    static func symmetricKey(_ key: String) -> SymmetricKey {
        SymmetricKey(data: Data(key.utf8))
    }

    public static func mac(_ body: String, key: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(body.utf8), using: symmetricKey(key))
            .map { String(format: "%02x", $0) }.joined()
    }

    /// Checks the code in constant time.
    public static func isValid(mac: String, body: String, key: String) -> Bool {
        guard let code = hexBytes(mac), code.count == SHA256.byteCount else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(code, authenticating: Data(body.utf8),
                                                      using: symmetricKey(key))
    }

    public static func sign<Value: Encodable>(_ value: Value, key: String) throws -> SignedMessage {
        let body = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        return SignedMessage(body: body, mac: mac(body, key: key))
    }

    static func hexBytes(_ hex: String) -> [UInt8]? {
        let chars = Array(hex.utf8)
        guard chars.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(chars.count / 2)
        for index in stride(from: 0, to: chars.count, by: 2) {
            guard let high = nibble(chars[index]), let low = nibble(chars[index + 1]) else { return nil }
            bytes.append(high << 4 | low)
        }
        return bytes
    }

    private static func nibble(_ c: UInt8) -> UInt8? {
        switch c {
        case 48...57: return c - 48
        case 97...102: return c - 87
        case 65...70: return c - 55
        default: return nil
        }
    }

    public enum Verdict {
        /// Answer it. `signReply` says whether to sign the reply with the request's nonce.
        case accept(SaveRequest, signReply: Bool)
        /// Refuse with the `key` error.
        case refuse
        /// Not a request at all.
        case unreadable
    }

    /// Decides whether to answer a line from a connection. From the network a request must be
    /// signed with the key, be recent, and use a nonce not seen before. From this Mac's
    /// loopback (the Simulator, Mac apps) a plain request is fine.
    public static func verify(_ line: Data, key: String, fromLoopback: Bool,
                              nonces: NonceCache, now: Date = Date()) -> Verdict {
        if let signed = try? JSONDecoder().decode(SignedMessage.self, from: line) {
            guard let request = try? JSONDecoder().decode(SaveRequest.self, from: Data(signed.body.utf8)) else {
                return .unreadable
            }
            if isValid(mac: signed.mac, body: signed.body, key: key),
               let ts = request.ts, abs(now.timeIntervalSince1970 - ts) <= maxClockSkew,
               let nonce = request.nonce, nonce.utf8.count >= 16, nonce.utf8.count <= 64,
               nonces.insert(nonce, now: now) {
                return .accept(request, signReply: true)
            }
            // A Simulator build whose key no longer matches still works on this Mac.
            return fromLoopback ? .accept(request, signReply: false) : .refuse
        }
        guard let request = try? JSONDecoder().decode(SaveRequest.self, from: line) else { return .unreadable }
        return fromLoopback ? .accept(request, signReply: false) : .refuse
    }
}

/// Nonces seen in the last couple of minutes, so a signed request can't be sent twice.
public final class NonceCache: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [String: TimeInterval] = [:]
    private let capacity: Int

    public init(capacity: Int = 10_000) {
        self.capacity = capacity
    }

    /// Records `nonce`. False if it was already used, or the cache is full of recent nonces.
    public func insert(_ nonce: String, now: Date = Date()) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let time = now.timeIntervalSince1970
        if seen.count >= capacity {
            seen = seen.filter { time - $0.value <= SaveAuth.maxClockSkew * 2 }
            if seen.count >= capacity { return false }
        }
        guard seen[nonce] == nil else { return false }
        seen[nonce] = time
        return true
    }
}
