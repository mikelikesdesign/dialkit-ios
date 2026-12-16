import Combine
import Foundation

public final class DialPanelState<Model: Codable & Equatable>: ObservableObject, Identifiable {
    public let id: UUID

    @Published public var name: String
    /// Use `updateValues(_:)` for in-place edits to a class or nested reference.
    /// Those edits may not invoke this property's observer.
    @Published public var values: Model {
        didSet {
            guard !isApplyingInternalChange, values != oldValue else { return }
            synchronizeValues()
        }
    }
    @Published public private(set) var presets: [DialPreset<Model>]
    @Published public private(set) var activePresetID: UUID?
    @Published public private(set) var baseVersionName = "V1"
    @Published public private(set) var versionSaveError: DialVersionSaveError?

    public private(set) var controls: [DialControl<Model>]

    @Published public private(set) var lockedPaths = Set<String>()
    private var selectedSnapshot: Model?
    private var selectedThumbnail: Data?
    var controlDefaults: Model { sourceDefaults }

    private var baseValues: Model
    /// The values your code declares, so Save changes writes only what differs.
    private var sourceDefaults: Model
    /// The initial value the code passed, to tell a real change apart from a repeat configure.
    private var codeInitial: Model
    /// Where this panel was created in your code, recorded automatically.
    public let sourceSite: DialSourceSite
    private var thumbnails: [UUID?: Data] = [:]
    private var missingThumbnails: Set<UUID?> = []
    private let versionStorage: DialVersionStorage<Model>?
    private let copyValues: ((Model) throws -> Model)?
    private var isApplyingInternalChange = false
    private let onAction: ((String) -> Void)?
    package let panelBox: AnyDialPanelBox

    // Save changes needs the absolute path of the file that creates the panel. Debug builds
    // record it with #filePath; release builds use #fileID so no path from the developer's
    // Mac is compiled into a shipped app.
    #if DEBUG
    /// Supply `copyValues` when Codable does not preserve all version state.
    /// It must return an equivalent model with independent mutable references,
    /// without mutating the supplied model. Persisted archives still use Codable.
    public convenience init(
        id: UUID = UUID(),
        name: String,
        initial: Model,
        controls: [DialControl<Model>],
        persistKey: String? = nil,
        defaultCollapsed: Bool? = nil,
        copyValues: ((Model) throws -> Model)? = nil,
        onAction: ((String) -> Void)? = nil,
        sourceFile: String = #filePath,
        sourceLine: Int = #line
    ) {
        self.init(id: id, name: name, initial: initial, controls: controls,
                  versionStorage: persistKey.map { DialVersionStorage($0) },
                  copyValues: copyValues, onAction: onAction,
                  sourceSite: DialSourceSite(file: sourceFile, line: sourceLine))
        panelBox.defaultCollapsed = defaultCollapsed
    }
    #else
    /// Supply `copyValues` when Codable does not preserve all version state.
    /// It must return an equivalent model with independent mutable references,
    /// without mutating the supplied model. Persisted archives still use Codable.
    public convenience init(
        id: UUID = UUID(),
        name: String,
        initial: Model,
        controls: [DialControl<Model>],
        persistKey: String? = nil,
        defaultCollapsed: Bool? = nil,
        copyValues: ((Model) throws -> Model)? = nil,
        onAction: ((String) -> Void)? = nil,
        sourceFile: String = #fileID,
        sourceLine: Int = #line
    ) {
        self.init(id: id, name: name, initial: initial, controls: controls,
                  versionStorage: persistKey.map { DialVersionStorage($0) },
                  copyValues: copyValues, onAction: onAction,
                  sourceSite: DialSourceSite(file: sourceFile, line: sourceLine))
        panelBox.defaultCollapsed = defaultCollapsed
    }
    #endif

    init(id: UUID = UUID(), name: String, initial: Model, controls: [DialControl<Model>],
         versionStorage: DialVersionStorage<Model>?, copyValues: ((Model) throws -> Model)? = nil,
         onAction: ((String) -> Void)? = nil,
         register: Bool = true,
         sourceSite: DialSourceSite = DialSourceSite(file: #filePath, line: #line)) {
        self.id = id
        self.sourceSite = sourceSite
        self.versionStorage = versionStorage
        self.copyValues = copyValues
        self.name = name
        self.controls = controls
        var normalizedInitial = initial
        for control in controls {
            control.node.normalize(current: &normalizedInitial, fallback: initial)
        }
        self.values = normalizedInitial
        self.baseValues = normalizedInitial
        let defaults = (try? copyValues?(normalizedInitial) ?? copyVersionValues(normalizedInitial)) ?? normalizedInitial
        self.sourceDefaults = defaults
        self.codeInitial = defaults
        self.presets = []
        self.activePresetID = nil
        self.onAction = onAction
        self.panelBox = AnyDialPanelBox(id: id)
        if let archive = versionStorage?.read() {
            codeInitial = archive.defaults ?? defaults
            baseVersionName = archive.baseName
            baseValues = archive.base
            presets = archive.presets
            activePresetID = presets.first { $0.id == archive.activeID }?.id
            applyInternalValueChange(activePresetID.flatMap { id in presets.first { $0.id == id }?.values } ?? baseValues)
            configure(initial: normalizedInitial, controls: controls)
        } else {
            versionStorage?.resetThumbnails()
        }
        keepEdits()
        self.panelBox.bind(to: self)
        if register { DialStore.shared.register(panelBox) }
    }

    deinit {
        DialStore.shared.unregister(panelBox)
    }

    /// Commit a batch of programmatic edits, publish the model, invalidate the
    /// selected version's preview, and persist it when storage is enabled.
    /// Use this for class models and value models containing references.
    public func updateValues(_ update: (inout Model) -> Void) {
        var updated = values
        update(&updated)
        applyInternalValueChange(updated)
        synchronizeValues()
    }

    public func configure(
        name: String? = nil,
        initial: Model? = nil,
        controls: [DialControl<Model>]
    ) {
        objectWillChange.send()

        // Capture every version before even the fallback is normalized: it can
        // share objects with the base or the selected version.
        func captureValues(_ model: Model) -> (Model) -> Bool {
            let matches = controls.map { $0.node.valueMatcher(for: model) }
            return { current in matches.allSatisfy { $0(current) } }
        }
        let baseMatches = captureValues(baseValues)
        let presetMatches = presets.map { captureValues($0.values) }

        let fallbackSeed = initial ?? sourceDefaults
        let previous = initial == nil ? nil : codeInitial
        var normalizedFallback = fallbackSeed
        for control in controls {
            control.node.normalize(current: &normalizedFallback, fallback: fallbackSeed)
        }

        var nextValues = values
        for control in controls {
            control.node.normalize(current: &nextValues, fallback: normalizedFallback, previous: previous)
        }

        var nextBase = baseValues
        for control in controls {
            control.node.normalize(current: &nextBase, fallback: normalizedFallback, previous: previous)
        }

        var nextPresets = presets
        for index in nextPresets.indices {
            var candidate = nextPresets[index].values
            for control in controls {
                control.node.normalize(current: &candidate, fallback: normalizedFallback, previous: previous)
            }
            nextPresets[index].values = candidate
        }

        if baseValues != nextBase || !baseMatches(nextBase) { discardThumbnail(for: nil) }
        for ((previous, next), matches) in zip(zip(presets, nextPresets), presetMatches)
        where previous.values != next.values || !matches(next.values) {
            discardThumbnail(for: next.id)
        }
        self.controls = controls
        self.baseValues = nextBase
        // Re-running configure with the same code value (e.g. from onAppear) must not forget
        // values saved since launch; only a different initial value from code replaces them.
        if initial != nil, normalizedFallback != codeInitial {
            let defaults = snapshot(normalizedFallback) ?? normalizedFallback
            self.sourceDefaults = defaults
            self.codeInitial = defaults
        }
        self.presets = nextPresets
        if let name {
            self.name = name
        }
        if var snapshot = selectedSnapshot {
            let matches = captureValues(snapshot)
            for control in controls { control.node.normalize(current: &snapshot, fallback: normalizedFallback, previous: previous) }
            if !matches(snapshot) { selectedThumbnail = nil }
            selectedSnapshot = snapshot
        }
        applyInternalValueChange(nextValues)
        persistVersions()
    }

    /// Returns false and sets `versionSaveError` if copying fails or changes values.
    /// Existing versions and selection are left intact on failure.
    @discardableResult
    public func savePreset(named name: String) -> Bool {
        let frozen: Model
        do {
            frozen = try copyValues?(values) ?? copyVersionValues(values)
        } catch {
            versionSaveError = .copyFailed
            return false
        }
        guard frozen == values,
              controls.allSatisfy({ $0.node.valueMatcher(for: values)(frozen) }) else {
            versionSaveError = .copyChangedValues
            return false
        }
        versionSaveError = nil
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = uniqueName(trimmed.isEmpty ? nextPresetName : trimmed)
        // A Codable model can contain class instances. Freeze the outgoing version
        // before the new version continues editing the live object graph.
        if let activePresetID, let index = presets.firstIndex(where: { $0.id == activePresetID }) {
            presets[index].values = frozen
        } else {
            baseValues = frozen
        }
        let preset = DialPreset(name: resolvedName, values: values)
        presets.append(preset)
        if let thumbnail = thumbnail(for: activePresetID) {
            setThumbnail(thumbnail, for: preset.id)
        }
        activePresetID = preset.id
        keepEdits()
        persistVersions()
        return true
    }

    public func loadPreset(id: UUID) {
        guard let preset = presets.first(where: { $0.id == id }) else { return }
        activePresetID = id
        applyInternalValueChange(preset.values)
        keepEdits()
        persistVersions()
    }

    public func clearActivePreset() {
        activePresetID = nil
        applyInternalValueChange(baseValues)
        keepEdits()
        persistVersions()
    }

    public func deletePreset(id: UUID) {
        guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
        let isDeletingActivePreset = activePresetID == id
        discardThumbnail(for: id)
        presets.removeAll { $0.id == id }
        missingThumbnails.remove(id)
        if isDeletingActivePreset {
            if index > 0 { loadPreset(id: presets[index - 1].id) } else { clearActivePreset() }
        } else {
            persistVersions()
        }
    }

    /// Pass nil to rename the editable base version.
    public func renameVersion(id: UUID?, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let id {
            guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
            presets[index].name = uniqueName(trimmed, excluding: id)
        } else {
            baseVersionName = uniqueName(trimmed, excluding: nil, includeBase: false)
        }
        persistVersions()
    }

    package func thumbnail(for id: UUID?) -> Data? {
        guard id == nil || presets.contains(where: { $0.id == id }) else { return nil }
        if thumbnails[id] == nil, !missingThumbnails.contains(id) {
            thumbnails[id] = versionStorage?.thumbnail(for: id)
            if thumbnails[id] == nil { missingThumbnails.insert(id) }
        }
        return thumbnails[id]
    }

    package func setThumbnail(_ data: Data, for id: UUID?) {
        guard data.count <= DialVersionStorage<Model>.thumbnailLimit,
              id == nil || presets.contains(where: { $0.id == id }),
              data != thumbnails[id] else { return }
        objectWillChange.send()
        missingThumbnails.remove(id)
        if id == activePresetID && !hasEdits { selectedThumbnail = data }
        thumbnails[id] = data
        versionStorage?.setThumbnail(data, for: id)
    }

    private func discardThumbnail(for id: UUID?) {
        guard missingThumbnails.insert(id).inserted else { return }
        thumbnails[id] = nil
        versionStorage?.setThumbnail(nil, for: id)
    }

    private func persistVersions() {
        versionStorage?.write(.init(base: baseValues, baseName: baseVersionName, presets: presets, activeID: activePresetID, defaults: sourceDefaults))
    }

    public func copyInstructionText() -> String {
        copyInstructionText(keys: nil)
    }

    /// The Copy prompt, limited to the given top-level keys when `keys` is set,
    /// such as the values Save changes couldn't write.
    package func copyInstructionText(keys: Set<String>?) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        var payload: DialJSON?
        if let keys, case let .object(fields)? = DialJSON(encoding: values) {
            payload = .object(fields.filter { keys.contains($0.key) })
        }
        let encoded: Data?
        if let payload {
            encoded = try? encoder.encode(payload)
        } else {
            encoded = try? encoder.encode(values)
        }
        guard let data = encoded,
              let json = String(data: data, encoding: .utf8) else {
            return ""
        }

        return """
        Update the DialKit configuration for \"\(name)\" with these values:

        ```json
        \(json)
        ```

        Apply these values as the new defaults in the DialKit configuration.
        """
    }

    /// The model's type name, which the Save changes helper looks up in your code.
    /// The model's full type name, such as `MyApp.Settings.Config`, so the helper can tell
    /// apart nested types that share a short name.
    package var modelTypeName: String {
        String(reflecting: Model.self)
    }

    /// Top-level properties whose current values differ from your code.
    /// Whether any value differs from your code. Cheap enough to check on every
    /// slider tick; `sourceEdits()` encodes the model and runs only on Save.
    package var hasSourceChanges: Bool {
        values != sourceDefaults
    }

    package func sourceEdits() -> [DialSourceEdit] {
        dialSourceEdits(values: values, defaults: sourceDefaults)
    }

    /// Record what the helper wrote: the values that were sent, not the current ones,
    /// which may have moved on while the save was in flight.
    package func markSourceSaved(_ edits: [DialSourceEdit]) {
        guard !edits.isEmpty,
              case var .object(fields)? = DialJSON(encoding: sourceDefaults) else { return }
        for edit in edits { fields[edit.key] = edit.new }
        if let merged = DialJSON.object(fields).decode(as: Model.self) {
            sourceDefaults = merged
            persistVersions()
            objectWillChange.send()
        }
    }

    package var nextPresetName: String {
        let names = Set(presets.map(\.name))
        // Earlier iOS and web saves used "Version N". Keep their names and count them.
        let highest = names.compactMap { name -> Int? in
            guard let match = name.wholeMatch(of: #/(?:V|Version )([0-9]+)/#) else { return nil }
            return Int(match.1)
        }.max() ?? 1
        var next = highest == Int.max ? 2 : max(1, highest) + 1
        while names.contains("V\(next)") || baseVersionName == "V\(next)" {
            next = next == Int.max ? 2 : next + 1
        }
        return "V\(next)"
    }

    package var presetSummaries: [DialPresetSummary] {
        presets.map { DialPresetSummary(id: $0.id, name: $0.name) }
    }

    package func resolvedControls() -> [DialResolvedControl] {
        controls.map { $0.node.resolve(state: self) }
    }

    func edit(path: String, _ change: (inout Model) -> Bool) {
        guard !lockedPaths.contains(path) else { return }
        var updated = values
        guard change(&updated) else { return }
        applyInternalValueChange(updated)
        synchronizeValues()
    }

    private var fields: [(String, DialField<Model>)] { controls.flatMap { $0.node.fields() } }

    public func setLocked(_ locked: Bool, for path: String) {
        if locked { lockedPaths.insert(path) } else { lockedPaths.remove(path) }
    }

    public func setOpen(_ open: Bool) { DialStore.shared.setPanelOpen(id, open: open) }
    public var isOpen: Bool? { DialStore.shared.getPanelOpen(id) }

    /// Controller writes deliberately bypass gesture locks.
    public func setValue<Value>(_ path: String, _ value: Value) { setValues([path: value]) }

    public func setValues(_ changes: [String: Any]) {
        var updated = values
        var changed = false
        func flattened(_ input: [String: Any], prefix: String) -> [String: Any] {
            var result = [String: Any]()
            for (key, value) in input {
                let path = dialResolvedPath(prefix: prefix, path: key)
                if let nested = value as? [String: Any] {
                    result.merge(flattened(nested, prefix: path)) { _, last in last }
                } else { result[path] = value }
            }
            return result
        }
        let input = flattened(changes, prefix: "")
        for (path, field) in fields {
            if let raw = input[path], field.assign(&updated, raw, sourceDefaults) { changed = true }
        }
        if changed {
            applyInternalValueChange(updated)
            synchronizeValues()
        }
    }

    public func randomize(in folder: String? = nil) { batch(folder, random: true) }
    public func reset(in folder: String? = nil) { batch(folder, random: false) }

    private func unlockedFields(in folder: String?) -> [(String, DialField<Model>)] {
        fields.filter { path, _ in
            !lockedPaths.contains(path) && (folder.map { path == $0 || path.hasPrefix($0 + ".") } ?? true)
        }
    }

    package func canReset(in folder: String?) -> Bool {
        unlockedFields(in: folder).contains { _, field in !field.matches(sourceDefaults)(values) }
    }

    private func batch(_ folder: String?, random: Bool) {
        let targets = unlockedFields(in: folder)
        guard random || canReset(in: folder) else { return }
        updateValues { model in
            for (path, field) in targets {
                if random { field.randomize?(&model, sourceDefaults) }
                else {
                    let locks = lockedPaths.filter { $0.hasPrefix(path + ".") }
                    field.reset(&model, sourceDefaults, Set(locks.map { String($0.dropFirst(path.count + 1)) }))
                }
            }
        }
    }

    public func resetValues() {
        guard let defaults = snapshot(sourceDefaults) else { return }
        activePresetID = nil
        applyInternalValueChange(defaults)
        synchronizeValues()
        keepEdits()
    }

    private func snapshot(_ model: Model) -> Model? {
        guard let copy = try? copyValues?(model) ?? copyVersionValues(model), copy == model,
              controls.allSatisfy({ $0.node.valueMatcher(for: model)(copy) }) else { return nil }
        return copy
    }

    public var hasEdits: Bool { selectedSnapshot.map { $0 != values } ?? false }

    public func keepEdits() {
        selectedSnapshot = snapshot(values)
        selectedThumbnail = thumbnail(for: activePresetID)
    }

    /// Move edits since selection to the new version. A direct switch instead keeps them in place.
    @discardableResult public func newVersion(named name: String = "") -> Bool {
        let oldID = activePresetID
        let previous = selectedSnapshot
        let preview = selectedThumbnail
        let edited = hasEdits
        guard savePreset(named: name) else { return false }
        if edited, let previous {
            if let oldID, let index = presets.firstIndex(where: { $0.id == oldID }) { presets[index].values = previous }
            else { baseValues = previous }
            if let preview { setThumbnail(preview, for: oldID) } else { discardThumbnail(for: oldID) }
            persistVersions()
        }
        return true
    }

    private func uniqueName(_ proposed: String, excluding: UUID? = nil, includeBase: Bool = true) -> String {
        var names = Set(presets.filter { $0.id != excluding }.map(\.name))
        if includeBase { names.insert(baseVersionName) }
        var result = proposed, suffix = 2
        while names.contains(result) {
            result = "\(proposed) \(suffix)"
            suffix += 1
        }
        return result
    }

    package func triggerAction(path: String) {
        onAction?(path)
    }

    private func synchronizeValues() {
        discardThumbnail(for: activePresetID)
        if let activePresetID, let index = presets.firstIndex(where: { $0.id == activePresetID }) {
            presets[index].values = values
        } else {
            baseValues = values
        }
        persistVersions()
    }

    private func applyInternalValueChange(_ newValue: Model) {
        isApplyingInternalChange = true
        values = newValue
        isApplyingInternalChange = false
    }
}

/// Value models already have independent copies, including non-coded properties.
private func copyVersionValues<Model: Codable>(_ model: Model) throws -> Model {
    func containsReference(_ value: Any) -> Bool {
        let mirror = Mirror(reflecting: value)
        return mirror.displayStyle == .class || mirror.children.contains { containsReference($0.value) }
    }
    guard containsReference(model) else { return model }
    // Property lists require a collection at the root, even when Model encodes
    // itself as a single scalar value.
    let data = try PropertyListEncoder().encode([model])
    return try PropertyListDecoder().decode([Model].self, from: data)[0]
}
