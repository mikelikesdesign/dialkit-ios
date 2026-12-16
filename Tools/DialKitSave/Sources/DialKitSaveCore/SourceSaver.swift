import Foundation
import SwiftParser
import SwiftSyntax

/// Writes tuned DialKit values into Swift source.
///
/// For each changed property it looks, in order, at:
/// 1. a labeled argument in the panel's `initial:` value, such as `CardModel(cornerRadius: 24)`;
/// 2. the property's default in the model's declaration, such as `var cornerRadius = 24.0`.
///
/// It only ever replaces a literal (number, Bool, string) or a DialSpring / DialTransition
/// value with another one, so the rest of the file is left exactly as it was.
public final class SourceSaver {
    public let root: URL
    private let fileManager = FileManager.default

    /// Directories that never hold your own source.
    static let skippedDirectories: Set<String> = [
        ".build", "build", "DerivedData", "Pods", "Carthage", "node_modules", "SourcePackages", "checkouts"
    ]

    public init(root: URL) {
        self.root = root.resolvingSymlinksInPath().standardizedFileURL
    }

    public struct Outcome {
        public var results: [SaveResult]
        /// Files written, relative to the root.
        public var files: [String]
        /// The panel's file isn't in this helper's project; another helper may own it.
        public var outsideProject = false
    }

    // MARK: - Applying a request

    public func apply(_ request: SaveRequest) -> Outcome {
        let edits = Array((request.edits ?? []).prefix(SaveLimits.edits))
        let session = Session(saver: self)
        var results: [SaveResult] = []

        var typeName = Self.simpleTypeName(request.type ?? "")
        session.modelQualifier = Self.enclosingTypes(request.type ?? "")
        var siteFile: ParsedFile?
        var initialCall: FunctionCallExprSyntax?
        var timeline: ExprSyntax?
        var initialProblem: String?

        // Only write for a real panel: the request must point at a DialPanelState call in a
        // Swift file under the root, and only that panel's model type can be edited. This keeps
        // a request from changing literals in arbitrary types elsewhere in the project.
        if let path = request.file {
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
            if !contains(url) {
                return Outcome(results: [], files: [], outsideProject: true)
            } else if let parsed = session.parsed(url) {
                siteFile = parsed
                let site = Self.panelCall(in: parsed, line: request.line ?? 0)
                if let call = site, call.calledExpression.trimmedDescription.split(separator: ".").last == "DialTimelineState" {
                    timeline = call.arguments.first { $0.label?.text == "clips" }?.expression
                    if timeline == nil { initialProblem = "missing timeline clips" }
                } else if let call = site {
                    let initial = call.arguments.first(where: { $0.label?.text == "initial" })?.expression
                    if let declared = Self.modelTypeName(of: call, initial: initial) {
                        if !typeName.isEmpty, declared != typeName {
                            initialProblem = "the panel at \(url.lastPathComponent):\(request.line ?? 0) uses `\(declared)`, not `\(typeName)`"
                        }
                        typeName = declared
                    }
                    if let initial, initialProblem == nil {
                        if let initialAsCall = initial.as(FunctionCallExprSyntax.self) {
                            initialCall = initialAsCall
                        } else {
                            initialProblem = "the panel's initial value isn't a `Model(...)` call, so DialKit can't tell where to write"
                        }
                    }
                } else {
                    initialProblem = "couldn't find the DialPanelState call at \(url.lastPathComponent):\(request.line ?? 0)"
                }
            } else {
                initialProblem = "couldn't read \(url.lastPathComponent)"
            }
        } else {
            initialProblem = "the panel didn't say where it was created"
        }

        for edit in edits {
            if let initialProblem {
                results.append(SaveResult(key: edit.key, path: edit.key, saved: false, reason: initialProblem))
                continue
            }
            if let timeline, let file = siteFile {
                results += session.writeTimeline(edit.new, old: edit.old, into: timeline, in: file, key: edit.key, path: edit.key, root: true)
                continue
            }
            if let initialCall, let file = siteFile,
               let argument = initialCall.arguments.first(where: { $0.label?.text == edit.key }) {
                results += session.write(edit.new, old: edit.old, into: argument.expression, in: file,
                                         typeHint: nil, key: edit.key, path: edit.key)
                continue
            }
            guard !typeName.isEmpty else {
                results.append(SaveResult(key: edit.key, path: edit.key, saved: false, reason: "the panel didn't say which model type it uses"))
                continue
            }
            results += session.writeDefault(edit.new, old: edit.old, property: edit.key, ofType: typeName,
                                            preferring: siteFile, key: edit.key, path: edit.key,
                                            qualifier: session.modelQualifier)
        }

        let written = session.commit()
        let failedWrite = written.failed
        if !failedWrite.isEmpty {
            results = results.map { result in
                guard result.saved, let file = session.fileForResult[result.path], failedWrite[file] != nil else { return result }
                return SaveResult(key: result.key, path: result.path, saved: false, reason: failedWrite[file])
            }
        }
        return Outcome(results: results, files: written.files.map(relativePath))
    }

    // MARK: - Files

    func contains(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard path.hasPrefix(rootPath), path.hasSuffix(".swift") else { return false }
        let components = path.dropFirst(rootPath.count).split(separator: "/")
        return !components.dropLast().contains { $0.hasPrefix(".") || Self.skippedDirectories.contains(String($0)) }
    }

    func relativePath(_ url: URL) -> String {
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        return url.path.hasPrefix(rootPath) ? String(url.path.dropFirst(rootPath.count)) : url.path
    }

    /// Swift files under the root, skipping build output, dependencies and hidden folders.
    func swiftFiles() -> [URL] {
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var files: [URL] = []
        for case let url as URL in enumerator {
            if Self.skippedDirectories.contains(url.lastPathComponent) {
                enumerator.skipDescendants()
                continue
            }
            guard url.pathExtension == "swift" else { continue }
            files.append(url.standardizedFileURL)
            if files.count >= SaveLimits.projectFiles { break }
        }
        return files
    }

    // MARK: - Syntax helpers

    /// The types a model is nested in, from `String(reflecting:)` such as
    /// `MyApp.Settings.Config` → `["Settings"]`. The first component is the module.
    static func enclosingTypes(_ name: String) -> [String]? {
        let withoutGenerics = name.split(separator: "<").first.map(String.init) ?? name
        guard !withoutGenerics.contains("(") else { return nil }
        let parts = withoutGenerics.split(separator: ".").map(String.init)
        guard parts.count >= 2 else { return nil }
        return Array(parts.dropFirst().dropLast())
    }

    static func simpleTypeName(_ name: String) -> String {
        let withoutGenerics = name.split(separator: "<").first.map(String.init) ?? name
        return withoutGenerics.split(separator: ".").last.map(String.init) ?? withoutGenerics
    }

    /// The model type a panel call names, from `DialPanelState<Model>(...)` or `initial: Model(...)`.
    static func modelTypeName(of call: FunctionCallExprSyntax, initial: ExprSyntax?) -> String? {
        let called = call.calledExpression.trimmedDescription
        if let open = called.firstIndex(of: "<"), let close = called.lastIndex(of: ">"), open < close {
            return simpleTypeName(String(called[called.index(after: open)..<close]).trimmingCharacters(in: .whitespaces))
        }
        guard let initialCall = initial?.as(FunctionCallExprSyntax.self) else { return nil }
        var name = initialCall.calledExpression.trimmedDescription
        if name.hasSuffix(".init") { name = String(name.dropLast(5)) }
        guard let first = name.first, first.isUppercase, name != "Self" else { return nil }
        return simpleTypeName(name)
    }

    /// The `DialPanelState(...)` call that starts on `line`, or the only one in the file.
    static func panelCall(in file: ParsedFile, line: Int) -> FunctionCallExprSyntax? {
        let finder = CallFinder(viewMode: .sourceAccurate)
        finder.walk(file.tree)
        let converter = SourceLocationConverter(fileName: file.url.path, tree: file.tree)
        let calls = finder.calls
        if let exact = calls.first(where: { $0.startLocation(converter: converter).line == line }) {
            return exact
        }
        // A multi-line call can report the line of its last argument on some toolchains.
        if let spanning = calls.first(where: {
            $0.startLocation(converter: converter).line <= line && $0.endLocation(converter: converter).line >= line
        }) {
            return spanning
        }
        return nil
    }
}

// MARK: - One request's work

struct ParsedFile {
    let url: URL
    let text: String
    let tree: SourceFileSyntax
}

private struct Replacement {
    let start: Int
    let end: Int
    let text: String
}

private final class Session {
    let saver: SourceSaver
    private var cache: [URL: ParsedFile] = [:]
    private var replacements: [URL: [Replacement]] = [:]
    private var projectFiles: [URL]?
    private var typeCache: [String: TypeLookup] = [:]
    /// Which file each saved path was written to, to report write failures.
    var fileForResult: [String: URL] = [:]
    /// Where the panel's model type is nested, so `Settings.Config` isn't confused with `Badge.Config`.
    var modelQualifier: [String]?

    init(saver: SourceSaver) {
        self.saver = saver
    }

    func parsed(_ url: URL) -> ParsedFile? {
        if let cached = cache[url] { return cached }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? Int, size <= SaveLimits.fileBytes,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let file = ParsedFile(url: url, text: text, tree: Parser.parse(source: text))
        cache[url] = file
        return file
    }

    // MARK: Finding a type's declaration

    enum TypeLookup {
        case found(ParsedFile, MemberBlockSyntax)
        case missing
        case ambiguous([String])
    }

    func lookup(type name: String, preferring preferred: ParsedFile?, qualifier: [String]? = nil) -> TypeLookup {
        let cacheKey = ((qualifier ?? []) + [name]).joined(separator: ".")
        if let preferred, let members = Self.members(of: name, in: preferred.tree, qualifier: qualifier), members.count == 1 {
            return .found(preferred, members[0])
        }
        if let cached = typeCache[cacheKey] { return cached }
        if projectFiles == nil { projectFiles = saver.swiftFiles() }
        var matches: [(ParsedFile, MemberBlockSyntax)] = []
        for url in projectFiles ?? [] {
            // Cheap filter before parsing.
            guard let data = FileManager.default.contents(atPath: url.path),
                  data.count <= SaveLimits.fileBytes,
                  let text = String(data: data, encoding: .utf8),
                  text.contains(name),
                  let file = parsed(url),
                  let members = Self.members(of: name, in: file.tree, qualifier: qualifier) else { continue }
            matches += members.map { (file, $0) }
        }
        let result: TypeLookup
        switch matches.count {
        case 0: result = .missing
        case 1: result = .found(matches[0].0, matches[0].1)
        default: result = .ambiguous(matches.map { saver.relativePath($0.0.url) })
        }
        typeCache[cacheKey] = result
        return result
    }

    /// Declarations of `name`; with a qualifier, only those nested exactly in those types.
    static func members(of name: String, in tree: SourceFileSyntax, qualifier: [String]? = nil) -> [MemberBlockSyntax]? {
        let finder = TypeFinder(name: name)
        finder.walk(tree)
        let found = finder.found.filter { qualifier == nil || $0.enclosing == qualifier! }.map(\.members)
        return found.isEmpty ? nil : found
    }

    /// The `var name ... = value` binding of a property in a member block.
    static func binding(named name: String, in members: MemberBlockSyntax) -> PatternBindingSyntax? {
        for member in members.members {
            guard let variable = member.decl.as(VariableDeclSyntax.self),
                  !variable.modifiers.contains(where: { $0.name.tokenKind == .keyword(.static) || $0.name.tokenKind == .keyword(.class) })
            else { continue }
            for binding in variable.bindings {
                let identifier = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text
                if identifier?.trimmingCharacters(in: CharacterSet(charactersIn: "`")) == name { return binding }
            }
        }
        return nil
    }

    // MARK: Writing values

    func writeDefault(_ new: JSONValue, old: JSONValue, property: String, ofType typeName: String,
                      preferring preferred: ParsedFile?, key: String, path: String,
                      qualifier: [String]? = nil) -> [SaveResult] {
        switch lookup(type: typeName, preferring: preferred, qualifier: qualifier) {
        case .missing:
            return [SaveResult(key: key, path: path, saved: false,
                               reason: "couldn't find `\(typeName)` in your code")]
        case let .ambiguous(files):
            return [SaveResult(key: key, path: path, saved: false,
                               reason: "found more than one `\(typeName)` (\(files.joined(separator: ", ")))")]
        case let .found(file, members):
            guard let binding = Self.binding(named: property, in: members) else {
                return [SaveResult(key: key, path: path, saved: false,
                                   reason: "couldn't find `\(property)` in `\(typeName)`")]
            }
            guard let value = binding.initializer?.value else {
                return [SaveResult(key: key, path: path, saved: false,
                                   reason: "`\(typeName).\(property)` has no default value to update")]
            }
            let typeHint = binding.typeAnnotation.map { SourceSaver.simpleTypeName($0.type.trimmedDescription) }
            return write(new, old: old, into: value, in: file, typeHint: typeHint, key: key, path: path)
        }
    }

    func write(_ new: JSONValue, old: JSONValue, into expression: ExprSyntax, in file: ParsedFile,
               typeHint: String?, key: String, path: String) -> [SaveResult] {
        func skip(_ reason: String) -> [SaveResult] {
            [SaveResult(key: key, path: path, saved: false, reason: reason)]
        }
        func replace(with text: String) -> [SaveResult] {
            let start = expression.positionAfterSkippingLeadingTrivia.utf8Offset
            let end = expression.endPositionBeforeTrailingTrivia.utf8Offset
            if expression.trimmedDescription != text {
                replacements[file.url, default: []].append(Replacement(start: start, end: end, text: text))
            }
            fileForResult[path] = file.url
            return [SaveResult(key: key, path: path, saved: true)]
        }

        switch new {
        case let .number(value):
            guard let literal = NumberLiteral(expression) else {
                return skip("its value in code isn't a number literal")
            }
            guard let text = SwiftLiteral.number(value, preferInteger: literal.isInteger) else {
                return skip("\(value) can't be written as a Swift number")
            }
            return replace(with: text)

        case let .bool(value):
            guard expression.is(BooleanLiteralExprSyntax.self) else {
                return skip("its value in code isn't `true` or `false`")
            }
            return replace(with: value ? "true" : "false")

        case let .string(value):
            guard !value.lowercased().hasPrefix("data:image/") else { return skip("uploaded images stay local") }
            guard let literal = expression.as(StringLiteralExprSyntax.self),
                  literal.openingQuote.tokenKind == .stringQuote,
                  literal.segments.allSatisfy({ $0.is(StringSegmentSyntax.self) }) else {
                return skip("its value in code isn't a plain string literal")
            }
            return replace(with: SwiftLiteral.string(value))

        case .object:
            let text = expression.trimmedDescription
            if let motion = SwiftLiteral.motion(new) {
                let explicitType = ["DialSpring", "DialTransition"].first { text.hasPrefix($0) }
                guard text.hasPrefix(".") || explicitType != nil else {
                    return skip("its value in code isn't a DialSpring or DialTransition value DialKit can replace")
                }
                return replace(with: (explicitType ?? "") + motion)
            }
            guard case let .object(newFields) = new else { return skip("unsupported value") }
            let oldFields: [String: JSONValue]
            if case let .object(fields) = old { oldFields = fields } else { oldFields = [:] }
            let changed = newFields.keys.sorted().filter { newFields[$0] != oldFields[$0] }
            if changed.isEmpty { return [] }

            guard let call = expression.as(FunctionCallExprSyntax.self) else {
                return skip("its value in code is computed, so DialKit can't edit it")
            }
            let called = call.calledExpression.trimmedDescription
            let typeName: String?
            if called.hasPrefix(".") || called == "Self" {
                typeName = typeHint
            } else {
                typeName = SourceSaver.simpleTypeName(called.hasSuffix(".init") ? String(called.dropLast(5)) : called)
            }
            var results: [SaveResult] = []
            for field in changed {
                let fieldPath = path + "." + field
                let fieldNew = newFields[field] ?? .null
                let fieldOld = oldFields[field] ?? .null
                if let argument = call.arguments.first(where: { $0.label?.text == field }) {
                    results += write(fieldNew, old: fieldOld, into: argument.expression, in: file,
                                     typeHint: nil, key: key, path: fieldPath)
                } else if let typeName {
                    results += writeDefault(fieldNew, old: fieldOld, property: field, ofType: typeName,
                                            preferring: file, key: key, path: fieldPath)
                } else {
                    results.append(SaveResult(key: key, path: fieldPath, saved: false,
                                              reason: "couldn't tell which type its value creates"))
                }
            }
            return results

        case let .array(values):
            guard case let .array(previous) = old, previous.count == values.count, (2...4).contains(values.count),
                  values.allSatisfy({ if case .number = $0 { return true }; return false }) else {
                return skip("expected a numeric pair or vector")
            }
            let elements: [ExprSyntax]
            if let array = expression.as(ArrayExprSyntax.self) {
                elements = array.elements.map(\.expression)
            } else if let point = expression.as(FunctionCallExprSyntax.self),
                      ["CGPoint", "CGPoint.init", ".init"].contains(point.calledExpression.trimmedDescription),
                      point.arguments.compactMap({ $0.label?.text }) == ["x", "y"] {
                elements = point.arguments.map(\.expression)
            } else { return skip("expected an array literal or CGPoint") }
            guard elements.count == values.count, elements.allSatisfy({ NumberLiteral($0) != nil }) else {
                return skip("coordinates must be number literals")
            }
            for i in elements.indices where previous[i] != values[i] {
                _ = write(values[i], old: previous[i], into: elements[i], in: file, typeHint: nil, key: key, path: path)
            }
            return [SaveResult(key: key, path: path, saved: true)]
        case .null:
            return skip("DialKit can't write this kind of value yet")
        }
    }

    // Stay within the literal clips dictionary. Never follow a computed timeline
    // into another declaration or rewrite the containing expression.
    func writeTimeline(_ new: JSONValue, old: JSONValue, into expression: ExprSyntax, in file: ParsedFile,
                       key: String, path: String, root: Bool = false) -> [SaveResult] {
        func skip(_ path: String) -> [SaveResult] {
            [SaveResult(key: key, path: path, saved: false, reason: "expected an explicit timeline literal")]
        }
        func child(_ name: String) -> ExprSyntax? {
            if let dictionary = expression.as(DictionaryExprSyntax.self),
               case let .elements(entries) = dictionary.content {
                return entries.first { $0.key.trimmedDescription == SwiftLiteral.string(name) }?.value
            }
            guard !root, let call = expression.as(FunctionCallExprSyntax.self),
                  ["DialClip", "DialStep", "DialTrack", ".init"].contains(call.calledExpression.trimmedDescription) else { return nil }
            return call.arguments.first { $0.label?.text == name }?.expression
        }
        if root {
            guard let target = child(key) else { return skip(path) }
            return writeTimeline(new, old: old, into: target, in: file, key: key, path: path)
        }
        if case let .array(values) = new, case let .array(previous) = old,
           let array = expression.as(ArrayExprSyntax.self), values.count == previous.count, values.count == array.elements.count {
            let elements = Array(array.elements)
            return values.indices.filter { values[$0] != previous[$0] }.flatMap { i in
                writeTimeline(values[i], old: previous[i], into: elements[i].expression, in: file, key: key, path: "\(path)[\(i)]")
            }
        }
        if case let .object(fields) = new, SwiftLiteral.motion(new) == nil, case let .object(previous) = old {
            return fields.keys.sorted().filter { fields[$0] != previous[$0] }.flatMap { name -> [SaveResult] in
                let subpath = path + "." + name
                guard let target = child(name), let field = fields[name] else { return skip(subpath) }
                return writeTimeline(field, old: previous[name] ?? .null, into: target, in: file, key: key, path: subpath)
            }
        }
        guard !expression.is(DictionaryExprSyntax.self) else { return skip(path) }
        if case .object = new, SwiftLiteral.motion(new) == nil { return skip(path) }
        return write(new, old: old, into: expression, in: file, typeHint: nil, key: key, path: path)
    }

    // MARK: Writing files

    /// Apply every replacement. A file that changed since it was read is left alone.
    func commit() -> (files: [URL], failed: [URL: String]) {
        var written: [URL] = []
        var failed: [URL: String] = [:]
        for (url, edits) in replacements.sorted(by: { $0.key.path < $1.key.path }) where !edits.isEmpty {
            guard let file = cache[url] else { continue }
            let sorted = edits.sorted { $0.start > $1.start }
            var previousStart = Int.max
            var overlapping = false
            for edit in sorted {
                if edit.end > previousStart { overlapping = true }
                previousStart = edit.start
            }
            if overlapping {
                failed[url] = "two values pointed at the same code in \(saver.relativePath(url))"
                continue
            }
            guard let current = try? String(contentsOf: url, encoding: .utf8), current == file.text else {
                failed[url] = "\(saver.relativePath(url)) changed on disk while saving; try again"
                continue
            }
            var bytes = Array(file.text.utf8)
            for edit in sorted {
                bytes.replaceSubrange(edit.start..<edit.end, with: Array(edit.text.utf8))
            }
            do {
                try Data(bytes).write(to: url, options: .atomic)
                written.append(url)
            } catch {
                failed[url] = "couldn't write \(saver.relativePath(url)): \(error.localizedDescription)"
            }
        }
        return (written, failed)
    }
}

// MARK: - Literals

private struct NumberLiteral {
    let isInteger: Bool

    init?(_ expression: ExprSyntax) {
        var inner = expression
        if let prefix = expression.as(PrefixOperatorExprSyntax.self), prefix.operator.text == "-" {
            inner = prefix.expression
        }
        if inner.is(IntegerLiteralExprSyntax.self) {
            isInteger = true
        } else if inner.is(FloatLiteralExprSyntax.self) {
            isInteger = false
        } else {
            return nil
        }
    }
}

public enum SwiftLiteral {
    /// The shortest Swift literal that reads back as `value`.
    public static func number(_ value: Double, preferInteger: Bool) -> String? {
        guard value.isFinite else { return nil }
        if preferInteger, value.rounded() == value, abs(value) < 1e15 {
            return String(Int64(value))
        }
        let text = "\(value)"
        if text.contains("e") || text.contains(".") { return text }
        return text + ".0"
    }

    public static func string(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\0": out += "\\0"
            default:
                // Control and invisible formatting characters (including bidi overrides and
                // zero-width spaces) are written as escapes so they can't hide in the source.
                if scalar.value < 0x20 || scalar.value == 0x7F || scalar.properties.generalCategory == .format
                    || scalar.properties.generalCategory == .control
                    || scalar.properties.generalCategory == .lineSeparator
                    || scalar.properties.generalCategory == .paragraphSeparator {
                    out += "\\u{\(String(scalar.value, radix: 16))}"
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }

    /// A DialSpring or DialTransition, from its Codable JSON, as `.time(...)`, `.spring(...)` and so on.
    public static func motion(_ value: JSONValue) -> String? {
        guard case let .object(fields) = value, fields.count == 1, let (name, payload) = fields.first,
              case let .object(arguments) = payload else { return nil }
        func num(_ key: String) -> String? {
            guard case let .number(value)? = arguments[key] else { return nil }
            return number(value, preferInteger: true)
        }
        switch name {
        case "time":
            guard arguments.count == 2, let duration = num("duration"), let bounce = num("bounce") else { return nil }
            return ".time(duration: \(duration), bounce: \(bounce))"
        case "physics":
            guard arguments.count == 3, let stiffness = num("stiffness"), let damping = num("damping"),
                  let mass = num("mass") else { return nil }
            return ".physics(stiffness: \(stiffness), damping: \(damping), mass: \(mass))"
        case "easing":
            guard arguments.count == 2, let duration = num("duration"),
                  case let .object(bezier)? = arguments["bezier"], bezier.count == 4 else { return nil }
            let parts = ["x1", "y1", "x2", "y2"].compactMap { key -> String? in
                guard case let .number(value)? = bezier[key] else { return nil }
                return number(value, preferInteger: true).map { "\(key): \($0)" }
            }
            guard parts.count == 4 else { return nil }
            return ".easing(duration: \(duration), bezier: DialBezier(\(parts.joined(separator: ", "))))"
        case "spring":
            guard arguments.count == 1, let inner = arguments["_0"], let spring = motion(inner),
                  spring.hasPrefix(".time") || spring.hasPrefix(".physics") else { return nil }
            return ".spring(\(spring))"
        default:
            return nil
        }
    }
}

// MARK: - Visitors

private final class CallFinder: SyntaxVisitor {
    var calls: [FunctionCallExprSyntax] = []

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        let called = node.calledExpression.trimmedDescription
        let base = called.split(separator: "<").first.map(String.init) ?? called
        let labels = Set(node.arguments.compactMap { $0.label?.text })
        if base == "DialTimelineState" || base.hasSuffix(".DialTimelineState")
            || base == "DialPanelState" || base.hasSuffix(".DialPanelState")
            || (labels.contains("initial") && labels.contains("controls")) {
            calls.append(node)
        }
        return .visitChildren
    }
}

private final class TypeFinder: SyntaxVisitor {
    let name: String
    var found: [(members: MemberBlockSyntax, enclosing: [String])] = []
    private var stack: [String] = []

    init(name: String) {
        self.name = name
        super.init(viewMode: .sourceAccurate)
    }

    private func enter(_ typeName: String, _ members: MemberBlockSyntax?) {
        if typeName == name, let members { found.append((members, stack)) }
        stack.append(typeName)
    }

    override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind {
        enter(node.name.text, node.memberBlock)
        return .visitChildren
    }
    override func visitPost(_ node: StructDeclSyntax) { stack.removeLast() }

    override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind {
        enter(node.name.text, node.memberBlock)
        return .visitChildren
    }
    override func visitPost(_ node: ClassDeclSyntax) { stack.removeLast() }

    override func visit(_ node: EnumDeclSyntax) -> SyntaxVisitorContinueKind {
        enter(node.name.text, nil)
        return .visitChildren
    }
    override func visitPost(_ node: EnumDeclSyntax) { stack.removeLast() }

    override func visit(_ node: ExtensionDeclSyntax) -> SyntaxVisitorContinueKind {
        // `extension Settings { struct Config {} }` nests Config in Settings.
        let extended = node.extendedType.trimmedDescription.split(separator: ".").map(String.init)
        stack.append(contentsOf: extended)
        return .visitChildren
    }
    override func visitPost(_ node: ExtensionDeclSyntax) {
        let count = node.extendedType.trimmedDescription.split(separator: ".").count
        stack.removeLast(count)
    }
}
