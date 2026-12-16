import Combine
import Foundation

package protocol DialVersionPanel: AnyObject {
    var baseVersionName: String { get }
    var presetSummaries: [DialPresetSummary] { get }
    var activePresetID: UUID? { get }
    var nextPresetName: String { get }
    var versionSaveError: DialVersionSaveError? { get }
    @discardableResult func savePreset(named name: String) -> Bool
    func newVersion(named name: String) -> Bool
    var lockedPaths: Set<String> { get }
    func setLocked(_ locked: Bool, for path: String)
    func randomize(in folder: String?)
    func reset(in folder: String?)
    func canReset(in folder: String?) -> Bool
    func loadPreset(id: UUID)
    func clearActivePreset()
    func deletePreset(id: UUID)
    func renameVersion(id: UUID?, name: String)
    func thumbnail(for id: UUID?) -> Data?
    func setThumbnail(_ data: Data, for id: UUID?)
}

extension DialPanelState: DialVersionPanel {}

package final class AnyDialPanelBox: ObservableObject, Identifiable {
    package let id: UUID
    package var defaultCollapsed: Bool?
    package let objectWillChange = ObservableObjectPublisher()

    private var accordionExpandedStates: [String: Bool] = [:]
    private var nameProvider: (() -> String)?
    private var controlsProvider: (() -> [DialResolvedControl])?
    private weak var versions: (any DialVersionPanel)?
    private var copyTextProvider: (() -> String)?
    private var keyedCopyTextProvider: ((Set<String>) -> String)?
    private var sourceEditsProvider: (() -> [DialSourceEdit])?
    private var hasSourceChangesProvider: (() -> Bool)?
    private var markSourceSavedHandler: (([DialSourceEdit]) -> Void)?
    package private(set) var sourceSite: DialSourceSite?
    package private(set) var modelTypeName = ""
    private var cancellable: AnyCancellable?

    package init(id: UUID) {
        self.id = id
    }

    package var name: String { nameProvider?() ?? "" }
    package var controls: [DialResolvedControl] { controlsProvider?() ?? [] }
    package var presets: [DialPresetSummary] { versions?.presetSummaries ?? [] }
    package var activePresetID: UUID? { versions?.activePresetID }
    package var nextPresetName: String { versions?.nextPresetName ?? "V2" }
    package var baseVersionName: String { versions?.baseVersionName ?? "V1" }
    package var versionSaveError: DialVersionSaveError? { versions?.versionSaveError }
    package var copyInstructionText: String { copyTextProvider?() ?? "" }
    package func copyInstructionText(keys: Set<String>) -> String { keyedCopyTextProvider?(keys) ?? "" }
    package var sourceEdits: [DialSourceEdit] { sourceEditsProvider?() ?? [] }
    package var hasSourceChanges: Bool { hasSourceChangesProvider?() ?? false }
    package func markSourceSaved(_ edits: [DialSourceEdit]) { markSourceSavedHandler?(edits) }

    package func accordionExpanded(for id: String, default defaultValue: Bool) -> Bool {
        if let stored = accordionExpandedStates[id] {
            return stored
        }

        accordionExpandedStates[id] = defaultValue
        return defaultValue
    }

    package func setAccordionExpanded(_ isExpanded: Bool, for id: String) {
        guard accordionExpandedStates[id] != isExpanded else {
            return
        }

        accordionExpandedStates[id] = isExpanded
        objectWillChange.send()
    }

    package func pruneAccordionExpanded(validIDs: Set<String>) {
        accordionExpandedStates = accordionExpandedStates.filter { validIDs.contains($0.key) }
    }

    @discardableResult
    package func savePreset(named name: String) -> Bool {
        versions?.savePreset(named: name) ?? false
    }

    package func newVersion() -> Bool { versions?.newVersion(named: nextPresetName) ?? false }
    package func locked(_ path: String) -> Bool { versions?.lockedPaths.contains(path) == true }
    package func toggleLock(_ path: String) { versions?.setLocked(!locked(path), for: path) }
    package func canReset(_ folder: String?) -> Bool { versions?.canReset(in: folder) ?? false }
    package func randomize(_ folder: String? = nil) { versions?.randomize(in: folder) }
    package func reset(_ folder: String? = nil) { versions?.reset(in: folder) }

    package func loadPreset(id: UUID) {
        versions?.loadPreset(id: id)
    }

    package func clearActivePreset() {
        versions?.clearActivePreset()
    }

    package func deletePreset(id: UUID) {
        versions?.deletePreset(id: id)
    }

    package func renameVersion(id: UUID?, name: String) { versions?.renameVersion(id: id, name: name) }
    package func thumbnail(for id: UUID?) -> Data? { versions?.thumbnail(for: id) }
    package func setThumbnail(_ data: Data, for id: UUID?) { versions?.setThumbnail(data, for: id) }

    package func bind<Model>(to state: DialPanelState<Model>) where Model: Codable & Equatable {
        nameProvider = { [weak state] in state?.name ?? "" }
        controlsProvider = { [weak state] in state?.resolvedControls() ?? [] }
        versions = state
        copyTextProvider = { [weak state] in state?.copyInstructionText() ?? "" }
        keyedCopyTextProvider = { [weak state] keys in state?.copyInstructionText(keys: keys) ?? "" }
        sourceEditsProvider = { [weak state] in state?.sourceEdits() ?? [] }
        hasSourceChangesProvider = { [weak state] in state?.hasSourceChanges ?? false }
        markSourceSavedHandler = { [weak state] edits in state?.markSourceSaved(edits) }
        sourceSite = state.sourceSite
        modelTypeName = state.modelTypeName
        cancellable = state.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }
}

public final class DialStore: ObservableObject {
    public static let shared = DialStore()

    @Published package private(set) var panels: [AnyDialPanelBox] = []

    package let presentationRequests = PassthroughSubject<(UUID, Bool), Never>()
    private var openStates: [UUID: Bool] = [:]

    public func getPanelOpen(_ id: UUID) -> Bool? { openStates[id] }
    public func setPanelOpen(_ id: UUID, open: Bool) {
        guard panels.contains(where: { $0.id == id }) else { return }
        openStates[id] = open
        presentationRequests.send((id, open))
    }
    public func togglePanelOpen(_ id: UUID) { setPanelOpen(id, open: !(getPanelOpen(id) ?? false)) }
    package func didSetInlineOpen(_ id: UUID, open: Bool) { openStates[id] = open }

    package func didPresent(_ id: UUID?) {
        for panel in panels { openStates[panel.id] = panel.id == id }
    }

    private init() {}

    package func register(_ panel: AnyDialPanelBox) {
        if let index = panels.firstIndex(where: { $0.id == panel.id }) {
            panels[index] = panel
        } else {
            panels.append(panel)
        }
    }

    package func unregister(_ panel: AnyDialPanelBox) {
        guard panels.contains(where: { $0 === panel }) else { return }
        openStates[panel.id] = nil
        panels.removeAll { $0 === panel }
    }

    package func resetForTesting() {
        panels.removeAll()
    }
}
