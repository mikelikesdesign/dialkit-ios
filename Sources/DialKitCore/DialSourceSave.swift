import Foundation

/// Where a panel was declared in your code. DialKit records it automatically
/// so **Save changes** knows which file to update.
public struct DialSourceSite: Equatable, Codable, Sendable {
    public let file: String
    public let line: Int

    public init(file: String, line: Int) {
        self.file = file
        self.line = line
    }
}

/// A JSON value, used to describe model values to the Save changes helper.
package enum DialJSON: Equatable, Codable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([DialJSON])
    case object([String: DialJSON])

    package init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([DialJSON].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: DialJSON].self))
        }
    }

    package func encode(to encoder: Encoder) throws {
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

    package init?<Value: Encodable>(encoding value: Value) {
        guard let data = try? JSONEncoder().encode(value),
              let json = try? JSONDecoder().decode(DialJSON.self, from: data) else { return nil }
        self = json
    }

    package func decode<Value: Decodable>(as type: Value.Type) -> Value? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// One top-level model property whose value differs from your code.
package struct DialSourceEdit: Equatable, Codable, Sendable {
    package let key: String
    package let old: DialJSON
    package let new: DialJSON

    package init(key: String, old: DialJSON, new: DialJSON) {
        self.key = key
        self.old = old
        self.new = new
    }
}

/// What the app sends the `dialkit-save` helper on your Mac. One JSON line per connection.
package struct DialSourceRequest: Codable, Sendable {
    package var v = 1
    package var op: String
    package var file: String?
    package var line: Int?
    package var type: String?
    package var panel: String?
    package var edits: [DialSourceEdit]?
    /// The save key bundled into Debug builds. Phones must send it; the Simulator needn't.
    package var key: String?

    package init(op: String, file: String? = nil, line: Int? = nil,
                 type: String? = nil, panel: String? = nil, edits: [DialSourceEdit]? = nil,
                 key: String? = nil) {
        self.op = op
        self.file = file
        self.line = line
        self.type = type
        self.panel = panel
        self.edits = edits
        self.key = key
    }
}

/// The save key from the app's bundled `DialKitSaveKey` file, or else its Info.plist
/// `DialKitSaveKey` value. Nil when neither has one.
package func dialSaveKey(bundledFile: String?, infoValue: String?) -> String? {
    for candidate in [bundledFile, infoValue] {
        if let key = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            return key
        }
    }
    return nil
}

/// The helper's answer.
package struct DialSourceReply: Codable, Sendable {
    package struct Result: Codable, Equatable, Sendable {
        /// The top-level key the result belongs to, so the panel knows what was written.
        package var key: String
        /// The property path that was written or skipped, such as `style.cornerRadius`.
        package var path: String
        package var saved: Bool
        package var reason: String?

        package init(key: String, path: String, saved: Bool, reason: String? = nil) {
            self.key = key
            self.path = path
            self.saved = saved
            self.reason = reason
        }
    }

    /// The error a helper sends when the panel's file isn't in the project it watches.
    package static let outsideProject = "outside"
    /// The error a helper sends a phone whose build has no save key, or the wrong one.
    package static let wrongKey = "key"

    package var ok: Bool?
    /// A message to show when the helper couldn't handle the request.
    package var error: String?
    package var results: [Result]?
    package var files: [String]?

    package init(ok: Bool? = nil, error: String? = nil, results: [Result]? = nil, files: [String]? = nil) {
        self.ok = ok
        self.error = error
        self.results = results
        self.files = files
    }
}

/// The top-level properties of `values` that differ from `defaults`, as JSON.
/// A model that doesn't encode as a keyed object has nothing to save.
package func dialSourceEdits<Model: Encodable>(values: Model, defaults: Model) -> [DialSourceEdit] {
    guard case let .object(current)? = DialJSON(encoding: values),
          case let .object(original)? = DialJSON(encoding: defaults) else { return [] }
    return current.keys.sorted().compactMap { key in
        let new = current[key] ?? .null
        let old = original[key] ?? .null
        return new == old ? nil : DialSourceEdit(key: key, old: old, new: new)
    }
}

/// `defaults` with the given top-level keys taken from `values`, or nil if the
/// merged JSON no longer decodes as the model.
package func dialMergingSavedKeys<Model: Codable>(_ keys: Set<String>, from values: Model, into defaults: Model) -> Model? {
    guard case let .object(current)? = DialJSON(encoding: values),
          case var .object(merged)? = DialJSON(encoding: defaults) else { return nil }
    for key in keys { merged[key] = current[key] }
    return DialJSON.object(merged).decode(as: Model.self)
}
