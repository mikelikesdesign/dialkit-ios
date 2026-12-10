import Foundation

// The wire format shared with DialKit's DialSourceSave.swift. One JSON line each way.

public enum JSONValue: Equatable, Codable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case let .object(value): try container.encode(value)
        }
    }
}

public struct SaveEdit: Codable, Equatable, Sendable {
    public var key: String
    public var old: JSONValue
    public var new: JSONValue

    public init(key: String, old: JSONValue, new: JSONValue) {
        self.key = key
        self.old = old
        self.new = new
    }
}

public struct SaveRequest: Codable, Sendable {
    public var v: Int?
    public var op: String
    public var code: String?
    public var file: String?
    public var line: Int?
    public var type: String?
    public var panel: String?
    public var edits: [SaveEdit]?

    public init(op: String, code: String? = nil, file: String? = nil, line: Int? = nil,
                type: String? = nil, panel: String? = nil, edits: [SaveEdit]? = nil) {
        self.v = 1
        self.op = op
        self.code = code
        self.file = file
        self.line = line
        self.type = type
        self.panel = panel
        self.edits = edits
    }
}

public struct SaveResult: Codable, Equatable, Sendable {
    public var key: String
    public var path: String
    public var saved: Bool
    public var reason: String?

    public init(key: String, path: String, saved: Bool, reason: String? = nil) {
        self.key = key
        self.path = path
        self.saved = saved
        self.reason = reason
    }
}

public struct SaveReply: Codable, Sendable {
    public var ok: Bool?
    public var error: String?
    public var results: [SaveResult]?
    public var files: [String]?

    public init(ok: Bool? = nil, error: String? = nil, results: [SaveResult]? = nil, files: [String]? = nil) {
        self.ok = ok
        self.error = error
        self.results = results
        self.files = files
    }
}

/// Request limits, so a bad request can't make the helper do unbounded work.
public enum SaveLimits {
    public static let requestBytes = 1_000_000
    public static let edits = 500
    public static let fileBytes = 2_000_000
    public static let projectFiles = 20_000
}
