import Combine
import SwiftUI
import DialKitCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum DialTheme {
    #if canImport(UIKit)
    static let panelBackground = Color(uiColor: UIColor { traits in
        UIColor(white: traits.userInterfaceStyle == .dark ? 0.13 : 0.99, alpha: 1)
    })
    #else
    static let panelBackground = Color(nsColor: .windowBackgroundColor)
    #endif
    static let border = Color.primary.opacity(0.10)
    static let borderSoft = Color.primary.opacity(0.06)
    static let surface = Color.primary.opacity(0.05)
    static let surfaceActive = Color.primary.opacity(0.11)
    static let textRoot = Color.primary
    static let textSection = Color.primary.opacity(0.70)
    static let textLabel = Color.primary.opacity(0.70)
    static let textMuted = Color.primary.opacity(0.40)
    static let shadow = Color.black.opacity(0.45)
}

private extension DialSpringEditorMode {
    var label: String {
        switch self {
        case .simple:
            return "Time"
        case .advanced:
            return "Physics"
        }
    }
}

private extension DialTransitionMode {
    var label: String {
        switch self {
        case .easing:
            return "Easing"
        case .simple:
            return "Time"
        case .advanced:
            return "Physics"
        }
    }
}

package enum DialDrawerPresentation: Equatable {
    case hidden
    case medium
    case tall

    var isExpanded: Bool {
        self != .hidden
    }
}

package enum DialFABStorage {
    private struct StoredPoint: Codable {
        let x: Double
        let y: Double
    }

    package static func key(for storageID: String) -> String {
        "DialKit.fab-position.\(storageID)"
    }

    package static func load(storageID: String, userDefaults: UserDefaults = .standard) -> CGPoint? {
        guard let data = userDefaults.data(forKey: key(for: storageID)),
              let point = try? JSONDecoder().decode(StoredPoint.self, from: data) else {
            return nil
        }

        return CGPoint(x: point.x, y: point.y)
    }

    package static func save(_ point: CGPoint?, storageID: String, userDefaults: UserDefaults = .standard) {
        let storageKey = key(for: storageID)
        guard let point else {
            userDefaults.removeObject(forKey: storageKey)
            return
        }

        let stored = StoredPoint(x: point.x, y: point.y)
        guard let data = try? JSONEncoder().encode(stored) else {
            return
        }

        userDefaults.set(data, forKey: storageKey)
    }
}

package func dialNextDrawerPresentation(from current: DialDrawerPresentation, translationHeight: CGFloat) -> DialDrawerPresentation {
    guard abs(translationHeight) > 40 else {
        return current
    }

    if translationHeight < 0 {
        switch current {
        case .hidden:
            return .medium
        case .medium:
            return .tall
        case .tall:
            return .tall
        }
    }

    switch current {
    case .tall:
        return .medium
    case .medium:
        return .hidden
    case .hidden:
        return .hidden
    }
}

package func dialInitialDrawerPresentation(
    defaultOpen: Bool,
    externalIsPresented: Bool? = nil
) -> DialDrawerPresentation {
    dialResolvedExternalDrawerPresentation(isPresented: externalIsPresented)
        ?? (defaultOpen ? .medium : .hidden)
}

package func dialInitialDrawerOverlayVisibility(
    defaultOpen: Bool,
    externalIsPresented: Bool? = nil
) -> Bool {
    externalIsPresented ?? defaultOpen
}

package func dialResolvedExternalDrawerPresentation(isPresented: Bool?) -> DialDrawerPresentation? {
    guard let isPresented else {
        return nil
    }

    return isPresented ? .medium : .hidden
}

package func dialResolvedExternalDrawerBindingValue(
    presentation: DialDrawerPresentation,
    isDrivenByHost: Bool
) -> Bool? {
    guard isDrivenByHost else {
        return nil
    }

    return presentation.isExpanded
}

package func dialNextStagedDrawerOpenRequestID(after current: UInt) -> UInt {
    current &+ 1
}

package func dialShouldExecuteStagedDrawerOpen(
    requestID: UInt,
    currentRequestID: UInt,
    pendingPresentation: DialDrawerPresentation?,
    externalIsPresented: Bool? = nil,
    isDrivenByHost: Bool
) -> Bool {
    guard requestID == currentRequestID,
          let pendingPresentation,
          pendingPresentation.isExpanded else {
        return false
    }

    guard !isDrivenByHost else {
        return dialResolvedExternalDrawerPresentation(isPresented: externalIsPresented)?.isExpanded == true
    }

    return true
}

package func dialHasVisibleOrPendingDrawerPresentation(
    presentation: DialDrawerPresentation,
    pendingPresentation: DialDrawerPresentation?
) -> Bool {
    presentation.isExpanded || pendingPresentation != nil
}

package func dialShouldTreatDrawerAsAlreadyOpen(
    presentation: DialDrawerPresentation,
    pendingPresentation: DialDrawerPresentation?,
    targetPresentation: DialDrawerPresentation
) -> Bool {
    presentation == targetPresentation || pendingPresentation == targetPresentation
}

package func dialShouldHideDrawerOverlayImmediately(
    presentation: DialDrawerPresentation,
    pendingPresentation: DialDrawerPresentation?
) -> Bool {
    presentation == .hidden && pendingPresentation != nil
}

package func dialShouldPersistFABPosition(showsFAB: Bool) -> Bool {
    showsFAB
}

package func dialResolvedPanelSelection(current: UUID?, available: [UUID]) -> UUID? {
    guard !available.isEmpty else {
        return nil
    }

    if let current, available.contains(current) {
        return current
    }

    return available.first
}

package let dialDrawerContentInset: CGFloat = 12
package let dialDrawerHorizontalInset: CGFloat = 8
package let dialDrawerToolbarBottomPadding: CGFloat = 6
/// New version and the grid button sit in their own row under the toolbar, like web's gallery row.
/// A 1pt divider, 6pt of space, then the 44pt buttons.
package let dialVersionsRowHeight: CGFloat = 1 + 6 + 44
package let dialVersionsRowBottomPadding: CGFloat = 6
package let dialVersionsRowSectionHeight: CGFloat = dialVersionsRowHeight + dialVersionsRowBottomPadding
/// Empty space the version strip keeps under its labels (its 3pt scroll padding and 5pt bottom
/// padding). The hairline below the strip moves up by this much so its gaps match.
package let dialVersionStripTrailingSpace: CGFloat = 3 + 5
/// The hairline that closes the versions area before the controls, as on web: 6pt, 1pt, 6pt,
/// the same spacing as the hairline above New version. When it follows the version strip, it
/// sits `dialVersionStripTrailingSpace` higher so the visible gaps stay 6pt.
package let dialVersionsDividerSectionHeight: CGFloat = 6 + 1 + 6 - dialVersionStripTrailingSpace

package struct DialSectionDividerVisibility: Equatable {
    package let showsTopDivider: Bool
    package let showsBottomDivider: Bool
}

private let dialDrawerHandleSectionHeight: CGFloat = 27
private let dialDrawerPanelPickerSectionHeight: CGFloat = 40
private let dialDrawerToolbarSectionHeight: CGFloat = 44 + dialDrawerToolbarBottomPadding

package func dialDrawerShowsPanelPicker(panelCount: Int) -> Bool {
    panelCount > 1
}

package func dialResolvedDrawerWidth(containerWidth: CGFloat) -> CGFloat {
    max(containerWidth - (dialDrawerHorizontalInset * 2), 0)
}

package func dialResolvedKeyboardAvoidanceInset(keyboardOverlap: CGFloat) -> CGFloat {
    max(keyboardOverlap, 0)
}

package func dialDrawerBottomPadding(safeAreaBottom: CGFloat, keyboardOverlap: CGFloat) -> CGFloat {
    // The rows are inset horizontally, so 24pt clears the rounded corners on iPhone.
    let cornerClearance = min(safeAreaBottom, 24)
    let lift = dialResolvedKeyboardAvoidanceInset(keyboardOverlap: keyboardOverlap)
    return max(dialDrawerContentInset, cornerClearance - lift)
}

package func dialResolvedDrawerAvailableHeight(containerHeight: CGFloat, keyboardOverlap: CGFloat) -> CGFloat {
    max(containerHeight - dialResolvedKeyboardAvoidanceInset(keyboardOverlap: keyboardOverlap), 0)
}

package enum DialTextEntryBehavior: Equatable {
    case standard
    case drawer
}

package enum DialTextEntryScrollTarget: Equatable {
    case bottom
    case drawerEditing
}

package enum DialDrawerPresentationChangeSource: Equatable {
    case user
    case textEntryAuto
}

private let dialDrawerTopMargin: CGFloat = 12
private let dialDrawerEditingRevealInset: CGFloat = 160

package struct DialDrawerMaximumHeights: Equatable {
    package let medium: CGFloat
    package let tall: CGFloat
}

package func dialDrawerHasActiveKeyboardTextEntry(
    behavior: DialTextEntryBehavior,
    focusedTextEntryID: String?,
    keyboardOverlap: CGFloat
) -> Bool {
    behavior == .drawer
        && focusedTextEntryID != nil
        && dialResolvedKeyboardAvoidanceInset(keyboardOverlap: keyboardOverlap) > 0.5
}

package func dialDrawerUsesExpandedKeyboardLayout(
    behavior: DialTextEntryBehavior,
    keyboardOverlap: CGFloat
) -> Bool {
    behavior == .drawer
        && dialResolvedKeyboardAvoidanceInset(keyboardOverlap: keyboardOverlap) > 0.5
}

package func dialResolvedDrawerTallMaximumHeight(
    availableHeight: CGFloat,
    keyboardOverlap: CGFloat,
    textEntryBehavior: DialTextEntryBehavior = .standard,
    focusedTextEntryID: String? = nil
) -> CGFloat {
    let availableHeight = max(availableHeight, 0)
    let defaultHeight = min(availableHeight * 0.90, max(availableHeight - dialDrawerTopMargin, 0))

    guard dialDrawerUsesExpandedKeyboardLayout(
        behavior: textEntryBehavior,
        keyboardOverlap: keyboardOverlap
    ) else {
        return defaultHeight
    }

    return max(availableHeight - dialDrawerTopMargin, 0)
}

package func dialResolvedDrawerMaximumHeights(
    containerHeight: CGFloat,
    keyboardOverlap: CGFloat,
    textEntryBehavior: DialTextEntryBehavior = .standard,
    focusedTextEntryID: String? = nil
) -> DialDrawerMaximumHeights {
    let availableHeight = dialResolvedDrawerAvailableHeight(
        containerHeight: containerHeight,
        keyboardOverlap: keyboardOverlap
    )

    return DialDrawerMaximumHeights(
        medium: min(availableHeight * 0.58, 560),
        tall: dialResolvedDrawerTallMaximumHeight(
            availableHeight: availableHeight,
            keyboardOverlap: keyboardOverlap,
            textEntryBehavior: textEntryBehavior,
            focusedTextEntryID: focusedTextEntryID
        )
    )
}

package func dialDrawerChromeHeight(panelCount: Int) -> CGFloat {
    dialDrawerHandleSectionHeight
        + dialDrawerToolbarSectionHeight
        + (dialDrawerShowsPanelPicker(panelCount: panelCount) ? dialDrawerPanelPickerSectionHeight : 0)
}

package func dialDrawerHeightCap(
    presentation: DialDrawerPresentation,
    mediumMaxHeight: CGFloat,
    tallMaxHeight: CGFloat
) -> CGFloat {
    switch presentation {
    case .hidden:
        return 0
    case .medium:
        return mediumMaxHeight
    case .tall:
        return tallMaxHeight
    }
}

package func dialResolvedDrawerHeight(
    presentation: DialDrawerPresentation,
    intrinsicContentHeight: CGFloat,
    mediumMaxHeight: CGFloat,
    tallMaxHeight: CGFloat,
    textEntryBehavior: DialTextEntryBehavior = .standard,
    focusedTextEntryID: String? = nil,
    keyboardOverlap: CGFloat = 0
) -> CGFloat {
    guard presentation != .hidden else {
        return 0
    }

    if presentation == .tall,
       dialDrawerUsesExpandedKeyboardLayout(
        behavior: textEntryBehavior,
        keyboardOverlap: keyboardOverlap
       ) {
        return dialDrawerHeightCap(
            presentation: presentation,
            mediumMaxHeight: mediumMaxHeight,
            tallMaxHeight: tallMaxHeight
        )
    }

    return min(max(intrinsicContentHeight, 0), dialDrawerHeightCap(
        presentation: presentation,
        mediumMaxHeight: mediumMaxHeight,
        tallMaxHeight: tallMaxHeight
    ))
}

package func dialDrawerControlsHeightCap(
    presentation: DialDrawerPresentation,
    panelCount: Int,
    mediumMaxHeight: CGFloat,
    tallMaxHeight: CGFloat
) -> CGFloat {
    max(
        dialDrawerHeightCap(
            presentation: presentation,
            mediumMaxHeight: mediumMaxHeight,
            tallMaxHeight: tallMaxHeight
        ) - dialDrawerChromeHeight(panelCount: panelCount),
        0
    )
}

package func dialDrawerControlsShouldScroll(
    intrinsicContentHeight: CGFloat,
    maxHeight: CGFloat?,
    focusedTextEntryID: String? = nil,
    keyboardOverlap: CGFloat = 0
) -> Bool {
    if focusedTextEntryID != nil || dialResolvedKeyboardAvoidanceInset(keyboardOverlap: keyboardOverlap) > 0.5 {
        return true
    }

    guard let maxHeight else {
        return false
    }

    return max(intrinsicContentHeight, 0) > max(maxHeight, 0) + 0.5
}

package func dialResolvedDrawerControlsViewportHeight(
    intrinsicContentHeight: CGFloat,
    maxHeight: CGFloat?,
    textEntryBehavior: DialTextEntryBehavior = .standard,
    focusedTextEntryID: String? = nil,
    keyboardOverlap: CGFloat = 0
) -> CGFloat {
    let intrinsicContentHeight = max(intrinsicContentHeight, 0)
    guard let maxHeight else {
        return intrinsicContentHeight
    }

    if dialDrawerUsesExpandedKeyboardLayout(
        behavior: textEntryBehavior,
        keyboardOverlap: keyboardOverlap
    ) {
        return max(maxHeight, 0)
    }

    return min(intrinsicContentHeight, max(maxHeight, 0))
}

package func dialResolvedControlsBottomInset(
    baseInset: CGFloat,
    keyboardOverlap: CGFloat,
    textEntryBehavior: DialTextEntryBehavior = .standard,
    focusedTextEntryID: String? = nil
) -> CGFloat {
    let baseInset = max(baseInset, 0)

    guard dialDrawerUsesExpandedKeyboardLayout(
        behavior: textEntryBehavior,
        keyboardOverlap: keyboardOverlap
    ) else {
        return max(baseInset + dialResolvedKeyboardAvoidanceInset(keyboardOverlap: keyboardOverlap), 0)
    }

    return baseInset + dialDrawerEditingRevealInset
}

package func dialResolvedTextEntryScrollTarget(
    textEntryBehavior: DialTextEntryBehavior = .standard,
    focusedTextEntryID: String? = nil,
    keyboardOverlap: CGFloat = 0
) -> DialTextEntryScrollTarget {
    guard dialDrawerHasActiveKeyboardTextEntry(
        behavior: textEntryBehavior,
        focusedTextEntryID: focusedTextEntryID,
        keyboardOverlap: keyboardOverlap
    ) else {
        return .bottom
    }

    return .drawerEditing
}

package func dialResolvedDrawerPresentationForTextEntry(
    presentation: DialDrawerPresentation,
    textEntryBehavior: DialTextEntryBehavior = .standard,
    focusedTextEntryID: String? = nil,
    keyboardOverlap: CGFloat = 0
) -> DialDrawerPresentation {
    guard presentation != .hidden else {
        return presentation
    }

    guard dialDrawerUsesExpandedKeyboardLayout(
        behavior: textEntryBehavior,
        keyboardOverlap: keyboardOverlap
    ) else {
        return presentation
    }

    return .tall
}

package func dialShouldPromoteDrawerForFocusedTextEntry(
    presentation: DialDrawerPresentation,
    focusedTextEntryID: String?
) -> Bool {
    presentation == .medium && focusedTextEntryID != nil
}

package func dialResolvedDrawerRestorePresentationBeforeTextEntry(
    currentPresentation: DialDrawerPresentation,
    storedPresentation: DialDrawerPresentation?,
    targetPresentation: DialDrawerPresentation,
    source: DialDrawerPresentationChangeSource
) -> DialDrawerPresentation? {
    switch source {
    case .user:
        return nil
    case .textEntryAuto:
        guard currentPresentation == .medium, targetPresentation == .tall else {
            return storedPresentation
        }

        return storedPresentation ?? currentPresentation
    }
}

package func dialResolvedDrawerRestorePresentationAfterTextEntryEnds(
    storedPresentation: DialDrawerPresentation?
) -> DialDrawerPresentation? {
    storedPresentation
}

package func dialTextEntryFocusID(for path: String) -> String {
    path
}

package func dialBezierTextEntryFocusID(for path: String) -> String {
    "\(path).bezier"
}

package func dialSnappedSliderValue(_ raw: Double, range: ClosedRange<Double>, step: Double) -> Double {
    dialRound(raw, step: step, within: range)
}

package func dialSliderValueByApplyingTranslation(
    _ translation: CGFloat,
    width: CGFloat,
    initialValue: Double,
    range: ClosedRange<Double>,
    step: Double
) -> Double {
    let safeWidth = max(width, 1)
    let fractionDelta = Double(translation / safeWidth)
    let raw = initialValue + fractionDelta * (range.upperBound - range.lowerBound)
    return dialSnappedSliderValue(raw, range: range, step: step)
}

package func dialShouldEmitSliderHaptic(previousValue: Double?, nextValue: Double) -> Bool {
    guard let previousValue else {
        return false
    }

    return previousValue != nextValue
}

package enum DialSliderGestureDisposition: Equatable {
    case undecided
    case slider
    case scroll
}

package func dialResolveSliderGestureDisposition(
    translation: CGSize,
    activationDistance: CGFloat = 10,
    horizontalBias: CGFloat = 1.25
) -> DialSliderGestureDisposition {
    let horizontalDistance = abs(translation.width)
    let verticalDistance = abs(translation.height)
    let totalDistance = hypot(horizontalDistance, verticalDistance)

    guard totalDistance >= activationDistance else {
        return .undecided
    }

    if horizontalDistance > verticalDistance * horizontalBias {
        return .slider
    }

    return .scroll
}

package func dialActivePresetName(activePresetID: UUID?, presets: [DialPresetSummary], baseName: String = "V1") -> String {
    presets.first(where: { $0.id == activePresetID })?.name ?? baseName
}

package enum DialPresetSelectionAction: Equatable {
    case clear
    case load(UUID)
}

package func dialPresetSelectionAction(for selection: UUID?) -> DialPresetSelectionAction {
    if let selection {
        return .load(selection)
    }

    return .clear
}

package func dialControlUsesSectionDivider(_ control: DialResolvedControl) -> Bool {
    switch control.kind {
    case .spring, .transition, .group:
        return true
    default:
        return false
    }
}

package func dialSectionDividerVisibility(at index: Int, in controls: [DialResolvedControl]) -> DialSectionDividerVisibility {
    guard controls.indices.contains(index), dialControlUsesSectionDivider(controls[index]) else {
        return DialSectionDividerVisibility(showsTopDivider: false, showsBottomDivider: false)
    }

    return DialSectionDividerVisibility(
        showsTopDivider: controls[..<index].contains(where: dialControlUsesSectionDivider),
        showsBottomDivider: false
    )
}

package func dialAccordionIDs(in controls: [DialResolvedControl]) -> Set<String> {
    controls.reduce(into: Set<String>()) { ids, control in
        ids.formUnion(dialAccordionIDs(in: control))
    }
}

private func dialAccordionIDs(in control: DialResolvedControl) -> Set<String> {
    switch control.kind {
    case let .group(group):
        return Set([control.id]).union(dialAccordionIDs(in: group.children))
    case .spring, .transition:
        return Set([control.id])
    default:
        return []
    }
}

#if canImport(UIKit)
@MainActor
private final class DialKeyboardObserver: ObservableObject {
    @Published private(set) var overlap: CGFloat = 0

    private var cancellables: Set<AnyCancellable> = []

    init(notificationCenter: NotificationCenter = .default) {
        notificationCenter.publisher(for: UIResponder.keyboardWillChangeFrameNotification)
            .merge(with: notificationCenter.publisher(for: UIResponder.keyboardWillHideNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] notification in
                self?.handleKeyboardNotification(notification)
            }
            .store(in: &cancellables)
    }

    private func handleKeyboardNotification(_ notification: Notification) {
        let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let nextOverlap: CGFloat

        if notification.name == UIResponder.keyboardWillHideNotification {
            nextOverlap = 0
        } else {
            let endFrame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .null
            let screenHeight = UIScreen.main.bounds.height
            nextOverlap = endFrame.isNull ? 0 : max(screenHeight - endFrame.minY, 0)
        }

        guard abs(overlap - nextOverlap) > 0.5 else {
            overlap = nextOverlap
            return
        }

        withAnimation(.easeOut(duration: duration)) {
            overlap = nextOverlap
        }
    }
}
#else
@MainActor
private final class DialKeyboardObserver: ObservableObject {
    @Published private(set) var overlap: CGFloat = 0
}
#endif

#if canImport(UIKit)
package func dialClampedFABCenter(
    _ point: CGPoint,
    in size: CGSize,
    safeAreaInsets: UIEdgeInsets,
    diameter: CGFloat,
    horizontalMargin: CGFloat,
    topMargin: CGFloat,
    bottomMargin: CGFloat
) -> CGPoint {
    let radius = diameter / 2
    let minX = radius + horizontalMargin + safeAreaInsets.left
    let maxX = max(minX, size.width - radius - horizontalMargin - safeAreaInsets.right)
    let minY = radius + topMargin + safeAreaInsets.top
    let maxY = max(minY, size.height - radius - bottomMargin - safeAreaInsets.bottom)

    return CGPoint(
        x: min(max(point.x, minX), maxX),
        y: min(max(point.y, minY), maxY)
    )
}

package func dialDefaultFABCenter(
    for position: DialPosition,
    in size: CGSize,
    safeAreaInsets: UIEdgeInsets,
    diameter: CGFloat,
    horizontalMargin: CGFloat,
    topMargin: CGFloat,
    bottomMargin: CGFloat
) -> CGPoint {
    let radius = diameter / 2
    let minX = radius + horizontalMargin + safeAreaInsets.left
    let maxX = max(minX, size.width - radius - horizontalMargin - safeAreaInsets.right)
    let minY = radius + topMargin + safeAreaInsets.top
    let maxY = max(minY, size.height - radius - bottomMargin - safeAreaInsets.bottom)

    switch position {
    case .topRight:
        return CGPoint(x: maxX, y: minY)
    case .topLeft:
        return CGPoint(x: minX, y: minY)
    case .bottomRight:
        return CGPoint(x: maxX, y: maxY)
    case .bottomLeft:
        return CGPoint(x: minX, y: maxY)
    }
}
#endif

struct DialDrawerHost: View {
    @ObservedObject private var store: DialStore
    let position: DialPosition
    let defaultOpen: Bool
    let storageID: String
    let showsFAB: Bool
    private let isPresented: Binding<Bool>?

    @State private var drawerPresentation: DialDrawerPresentation
    @State private var drawerVisualPresentation: DialDrawerPresentation
    @State private var showsDrawerOverlay: Bool
    @State private var selectedPanelID: UUID?
    @State private var fabPosition: CGPoint?
    @State private var drawerPresentationBeforeTextEntry: DialDrawerPresentation?
    @State private var pendingDrawerPresentation: DialDrawerPresentation?
    @State private var stagedDrawerOpenRequestID: UInt

    init(
        store: DialStore,
        position: DialPosition,
        defaultOpen: Bool,
        storageID: String,
        showsFAB: Bool,
        isPresented: Binding<Bool>? = nil
    ) {
        let defaultOpen = store.panels.first?.defaultCollapsed.map { !$0 } ?? defaultOpen
        let initialPresentation = dialInitialDrawerPresentation(
            defaultOpen: defaultOpen,
            externalIsPresented: isPresented?.wrappedValue
        )

        self._store = ObservedObject(wrappedValue: store)
        self.position = position
        self.defaultOpen = defaultOpen
        self.storageID = storageID
        self.showsFAB = showsFAB
        self.isPresented = isPresented
        self._drawerPresentation = State(initialValue: initialPresentation)
        self._drawerVisualPresentation = State(initialValue: initialPresentation == .hidden ? .medium : initialPresentation)
        self._showsDrawerOverlay = State(initialValue: dialInitialDrawerOverlayVisibility(
            defaultOpen: defaultOpen,
            externalIsPresented: isPresented?.wrappedValue
        ))
        self._selectedPanelID = State(initialValue: nil)
        self._fabPosition = State(initialValue: dialShouldPersistFABPosition(showsFAB: showsFAB)
            ? DialFABStorage.load(storageID: storageID)
            : nil)
        self._drawerPresentationBeforeTextEntry = State(initialValue: nil)
        self._pendingDrawerPresentation = State(initialValue: nil)
        self._stagedDrawerOpenRequestID = State(initialValue: 0)
    }

    private var activePanel: AnyDialPanelBox? {
        let resolvedID = dialResolvedPanelSelection(current: selectedPanelID, available: store.panels.map(\.id))
        return store.panels.first(where: { $0.id == resolvedID }) ?? store.panels.first
    }

    private var externalPresentationValue: Bool? {
        isPresented?.wrappedValue
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if showsDrawerOverlay, let activePanel {
                    ZStack(alignment: .bottom) {
                        if drawerPresentation.isExpanded {
                            Color.black.opacity(0.001)
                                .ignoresSafeArea()
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    hideDrawer()
                                }
                                // Gone at once when the drawer closes, so a quick tap on the
                                // returning button reaches it instead of this backdrop.
                                .transition(.identity)
                        }

                        DialDrawerPanel(
                            panel: activePanel,
                            panels: store.panels,
                            selectedPanelID: $selectedPanelID,
                            presentation: activeDrawerPresentation,
                            containerSize: proxy.size,
                            safeAreaBottom: proxy.safeAreaInsets.bottom,
                            onDrag: handleDrawerDrag,
                            onFocusedTextEntryChanged: { focusedTextEntryID in
                                if dialShouldPromoteDrawerForFocusedTextEntry(
                                    presentation: drawerPresentation,
                                    focusedTextEntryID: focusedTextEntryID
                                ) {
                                    presentDrawer(.tall, source: .textEntryAuto)
                                    return
                                }

                                guard focusedTextEntryID == nil else {
                                    return
                                }

                                restoreDrawerPresentationAfterTextEntryIfNeeded()
                            },
                            onDrawerTextEntryActivityChanged: { isActive in
                                guard !isActive else {
                                    return
                                }

                                restoreDrawerPresentationAfterTextEntryIfNeeded()
                            }
                        )
                        .padding(.horizontal, dialDrawerHorizontalInset)
                        .offset(y: drawerPresentation == .hidden ? proxy.size.height + 24 : 0)
                        .allowsHitTesting(drawerPresentation.isExpanded)
                    }
                }

                #if canImport(UIKit)
                // Always mounted: the button fades itself in UIKit, so it takes taps while it
                // fades in and keeps its place instead of being rebuilt after every close.
                if showsFAB {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .allowsHitTesting(false)

                        fabOverlay(in: proxy)
                    }
                    .ignoresSafeArea()
                }
                #else
                if showsFAB && fabIsVisible {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .allowsHitTesting(false)

                        fabOverlay(in: proxy)
                    }
                    .ignoresSafeArea()
                    .transition(.opacity.animation(fabAppearanceAnimation))
                }
                #endif
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear {
            if let selected = store.panels.first(where: { store.getPanelOpen($0.id) == true }) {
                selectedPanelID = selected.id
                if !drawerPresentation.isExpanded { presentDrawer(.medium) }
            } else {
                selectedPanelID = dialResolvedPanelSelection(current: selectedPanelID, available: store.panels.map(\.id))
            }
        }
        .onReceive(store.presentationRequests) { id, open in
            if open {
                selectedPanelID = id
                presentDrawer(.medium)
            } else if activePanel?.id == id { hideDrawer() }
        }
        .onChange(of: drawerPresentation.isExpanded ? activePanel?.id : nil, initial: true) { _, id in
            store.didPresent(id)
        }
        .onChange(of: store.panels.map(\.id)) { _, ids in
            selectedPanelID = dialResolvedPanelSelection(current: selectedPanelID, available: ids)
        }
        .onChange(of: fabPosition) { _, newValue in
            guard dialShouldPersistFABPosition(showsFAB: showsFAB) else {
                return
            }

            DialFABStorage.save(newValue, storageID: storageID)
        }
        .onChange(of: externalPresentationValue) { _, newValue in
            handleExternalPresentationChange(newValue)
        }
    }

    /// The button comes back as soon as the drawer starts closing, while the drawer is still
    /// sliding away underneath; it stays hidden from the tap until the drawer is closed again.
    private var fabIsVisible: Bool {
        !showsDrawerOverlay || (drawerPresentation == .hidden && pendingDrawerPresentation == nil)
    }

    private var activeDrawerPresentation: DialDrawerPresentation {
        drawerPresentation == .hidden ? drawerVisualPresentation : drawerPresentation
    }

    private func handleDrawerDrag(_ translationHeight: CGFloat) {
        let target = dialNextDrawerPresentation(from: drawerPresentation, translationHeight: translationHeight)
        guard target != drawerPresentation else {
            return
        }

        if target == .hidden {
            hideDrawer()
        } else {
            presentDrawer(target, source: .user)
        }
    }

    private func presentDrawer(
        _ target: DialDrawerPresentation,
        source: DialDrawerPresentationChangeSource = .user
    ) {
        drawerPresentationBeforeTextEntry = dialResolvedDrawerRestorePresentationBeforeTextEntry(
            currentPresentation: drawerPresentation,
            storedPresentation: drawerPresentationBeforeTextEntry,
            targetPresentation: target,
            source: source
        )

        if !showsDrawerOverlay {
            drawerVisualPresentation = target
            drawerPresentation = .hidden
            let requestID = dialNextStagedDrawerOpenRequestID(after: stagedDrawerOpenRequestID)
            stagedDrawerOpenRequestID = requestID
            pendingDrawerPresentation = target
            withAnimation(fabAppearanceAnimation) {
                showsDrawerOverlay = true
            }

            DispatchQueue.main.async {
                guard dialShouldExecuteStagedDrawerOpen(
                    requestID: requestID,
                    currentRequestID: stagedDrawerOpenRequestID,
                    pendingPresentation: pendingDrawerPresentation,
                    externalIsPresented: externalPresentationValue,
                    isDrivenByHost: isPresented != nil
                ) else {
                    return
                }

                pendingDrawerPresentation = nil
                withAnimation(drawerAnimation) {
                    drawerVisualPresentation = target
                    drawerPresentation = target
                }
            }

            syncExternalPresentationBinding(with: target)
            return
        }

        cancelStagedDrawerOpen()
        withAnimation(drawerAnimation) {
            drawerVisualPresentation = target
            drawerPresentation = target
        }

        syncExternalPresentationBinding(with: target)
    }

    private func hideDrawer() {
        let shouldHideOverlayImmediately = dialShouldHideDrawerOverlayImmediately(
            presentation: drawerPresentation,
            pendingPresentation: pendingDrawerPresentation
        )

        cancelStagedDrawerOpen()
        drawerPresentationBeforeTextEntry = nil
        drawerVisualPresentation = activeDrawerPresentation

        if shouldHideOverlayImmediately {
            syncExternalPresentationBinding(with: .hidden)

            withAnimation(fabAppearanceAnimation) {
                showsDrawerOverlay = false
            }
            return
        }

        withAnimation(drawerAnimation) {
            drawerPresentation = .hidden
        }

        syncExternalPresentationBinding(with: .hidden)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) {
            if drawerPresentation == .hidden {
                withAnimation(fabAppearanceAnimation) {
                    showsDrawerOverlay = false
                }
            }
        }
    }

    /// Critically damped, so the drawer slides into place without overshooting
    /// and never lifts off the bottom edge to show the app behind it.
    private var drawerAnimation: Animation {
        .spring(response: 0.32, dampingFraction: 1)
    }

    private var fabAppearanceAnimation: Animation {
        .spring(response: 0.22, dampingFraction: 0.9)
    }

    private func cancelStagedDrawerOpen() {
        pendingDrawerPresentation = nil
        stagedDrawerOpenRequestID = dialNextStagedDrawerOpenRequestID(after: stagedDrawerOpenRequestID)
    }

    private func handleExternalPresentationChange(_ newValue: Bool?) {
        guard let target = dialResolvedExternalDrawerPresentation(isPresented: newValue) else {
            return
        }

        if target.isExpanded {
            guard !dialShouldTreatDrawerAsAlreadyOpen(
                presentation: drawerPresentation,
                pendingPresentation: pendingDrawerPresentation,
                targetPresentation: target
            ) else {
                return
            }

            presentDrawer(target)
            return
        }

        guard dialHasVisibleOrPendingDrawerPresentation(
            presentation: drawerPresentation,
            pendingPresentation: pendingDrawerPresentation
        ) else {
            return
        }

        hideDrawer()
    }

    private func syncExternalPresentationBinding(with presentation: DialDrawerPresentation) {
        guard let resolvedValue = dialResolvedExternalDrawerBindingValue(
            presentation: presentation,
            isDrivenByHost: isPresented != nil
        ),
        let isPresented,
        isPresented.wrappedValue != resolvedValue else {
            return
        }

        isPresented.wrappedValue = resolvedValue
    }

    @ViewBuilder
    private func fabOverlay(in proxy: GeometryProxy) -> some View {
        #if canImport(UIKit)
        DraggableFABOverlay(
            containerSize: proxy.size,
            safeAreaInsets: proxy.safeAreaInsets.uiEdgeInsets,
            initialPosition: position,
            position: $fabPosition,
            isVisible: fabIsVisible,
            action: { presentDrawer(.medium) }
        )
        #else
        Button {
            presentDrawer(.medium)
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DialTheme.textRoot)
                .frame(width: 56, height: 56)
                .background(Circle().fill(DialTheme.panelBackground))
                .overlay {
                    Circle().stroke(DialTheme.border, lineWidth: 1)
                }
                .shadow(color: DialTheme.shadow, radius: 18, y: 6)
        }
        .buttonStyle(.plain)
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity,
            alignment: dialFallbackFABAlignment(for: position)
        )
        .padding(8)
        #endif
    }

    private func restoreDrawerPresentationAfterTextEntryIfNeeded() {
        guard let restoredPresentation = dialResolvedDrawerRestorePresentationAfterTextEntryEnds(
            storedPresentation: drawerPresentationBeforeTextEntry
        ) else {
            return
        }

        drawerPresentationBeforeTextEntry = nil

        withAnimation(drawerAnimation) {
            drawerVisualPresentation = restoredPresentation
            drawerPresentation = restoredPresentation
        }
    }
}

private struct DialDrawerPanel: View {
    @ObservedObject var panel: AnyDialPanelBox
    let panels: [AnyDialPanelBox]
    @Binding var selectedPanelID: UUID?
    let presentation: DialDrawerPresentation
    let containerSize: CGSize
    let safeAreaBottom: CGFloat
    let onDrag: (CGFloat) -> Void
    let onFocusedTextEntryChanged: (String?) -> Void
    let onDrawerTextEntryActivityChanged: (Bool) -> Void

    @State private var measuredControlsContentHeight: CGFloat = 0
    @State private var focusedTextEntryID: String?
    @StateObject private var keyboardObserver = DialKeyboardObserver()

    @ScaledMetric(relativeTo: .caption) private var preferredStripHeight: CGFloat = 78

    var body: some View {
        let width = dialResolvedDrawerWidth(containerWidth: containerSize.width)
        let keyboardOverlap = keyboardObserver.overlap
        let hasActiveKeyboardTextEntry = dialDrawerHasActiveKeyboardTextEntry(
            behavior: .drawer,
            focusedTextEntryID: focusedTextEntryID,
            keyboardOverlap: keyboardOverlap
        )
        let effectivePresentation = dialResolvedDrawerPresentationForTextEntry(
            presentation: presentation,
            textEntryBehavior: .drawer,
            focusedTextEntryID: focusedTextEntryID,
            keyboardOverlap: keyboardOverlap
        )
        let maximumHeights = dialResolvedDrawerMaximumHeights(
            containerHeight: containerSize.height,
            keyboardOverlap: keyboardOverlap,
            textEntryBehavior: .drawer,
            focusedTextEntryID: focusedTextEntryID
        )
        let controlsHeightCap = dialDrawerControlsHeightCap(
            presentation: effectivePresentation,
            panelCount: panels.count,
            mediumMaxHeight: maximumHeights.medium,
            tallMaxHeight: maximumHeights.tall
        )
        let stripHeight = panel.presets.isEmpty ? 0 : preferredStripHeight
        // When space is tight, scroll the strip with the controls so both stay reachable.
        let pinsStrip = stripHeight > 0
            && controlsHeightCap >= stripHeight + dialVersionsRowSectionHeight + dialVersionsDividerSectionHeight + 44
        let pinnedHeight = pinsStrip ? stripHeight + dialVersionsRowSectionHeight + dialVersionsDividerSectionHeight : 0
        let intrinsicHeight = dialDrawerChromeHeight(panelCount: panels.count) + pinnedHeight + measuredControlsContentHeight
        let resolvedHeight = dialResolvedDrawerHeight(
            presentation: effectivePresentation,
            intrinsicContentHeight: intrinsicHeight,
            mediumMaxHeight: maximumHeights.medium,
            tallMaxHeight: maximumHeights.tall,
            textEntryBehavior: .drawer,
            focusedTextEntryID: focusedTextEntryID,
            keyboardOverlap: keyboardOverlap
        )

        VStack(alignment: .leading, spacing: 0) {
            Capsule()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 42, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
                .padding(.bottom, 12)

            if dialDrawerShowsPanelPicker(panelCount: panels.count) {
                panelPicker
                    .padding(.horizontal, dialDrawerContentInset)
                    .padding(.bottom, 8)
            }

            DialPanelControlsView(
                panel: panel,
                toolbarBottomPadding: dialDrawerToolbarBottomPadding,
                contentBottomPadding: dialDrawerBottomPadding(
                    safeAreaBottom: safeAreaBottom,
                    keyboardOverlap: keyboardOverlap
                ),
                maxControlsHeight: controlsHeightCap - pinnedHeight,
                versionStripHeight: stripHeight,
                pinsVersionStrip: pinsStrip,
                keyboardOverlap: keyboardOverlap,
                textEntryBehavior: .drawer,
                onFocusedTextEntryChanged: { newValue in
                    focusedTextEntryID = newValue
                    onFocusedTextEntryChanged(newValue)
                },
                onMeasuredControlsHeight: { newHeight in
                    guard abs(measuredControlsContentHeight - newHeight) > 0.5 else {
                        return
                    }

                    measuredControlsContentHeight = newHeight
                }
            )
        }
        .frame(width: width)
        .frame(height: measuredControlsContentHeight > 0 ? resolvedHeight : nil, alignment: .top)
        .background {
            DialPanelBackground(shape: dialDrawerShape)
        }
        .overlay {
            dialDrawerShape
                .stroke(DialTheme.border, lineWidth: 1)
        }
        .clipShape(dialDrawerShape)
        .shadow(color: DialTheme.shadow, radius: 32, y: 8)
        .contentShape(dialDrawerShape)
        .dialVersionCaptureBoundary()
        .offset(y: -dialResolvedKeyboardAvoidanceInset(keyboardOverlap: keyboardOverlap))
        .gesture(
            DragGesture(minimumDistance: 16)
                .onEnded { gesture in
                    guard abs(gesture.translation.height) > abs(gesture.translation.width) else { return }
                    onDrag(gesture.translation.height)
                }
        )
        .onAppear {
            onDrawerTextEntryActivityChanged(hasActiveKeyboardTextEntry)
        }
        .onChange(of: hasActiveKeyboardTextEntry) { _, newValue in
            onDrawerTextEntryActivityChanged(newValue)
        }
    }

    private var panelPicker: some View {
        Menu {
            ForEach(panels) { candidate in
                Button(candidate.name) {
                    selectedPanelID = candidate.id
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(panel.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DialTheme.textRoot)
                    .lineLimit(1)

                Spacer(minLength: 0)

                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DialTheme.textLabel.opacity(0.8))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .padding(.horizontal, 10)
            .background(DialRowBackground(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

private struct DialPanelControlsView: View {
    @ObservedObject var panel: AnyDialPanelBox
    let toolbarBottomPadding: CGFloat
    let contentBottomPadding: CGFloat
    let maxControlsHeight: CGFloat?
    let versionStripHeight: CGFloat
    let pinsVersionStrip: Bool
    let keyboardOverlap: CGFloat
    let textEntryBehavior: DialTextEntryBehavior
    let onFocusedTextEntryChanged: ((String?) -> Void)?
    let onMeasuredControlsHeight: ((CGFloat) -> Void)?

    @Environment(\.dialCaptureVersion) private var captureVersion
    @Environment(\.dialShortcuts) private var shortcuts
    @State private var showsHistory = false
    @State private var showsVersionSaveError = false
    @State private var measuredControlsContentHeight: CGFloat = 0
    @State private var focusedTextEntryID: String?

    init(
        panel: AnyDialPanelBox,
        toolbarBottomPadding: CGFloat = 8,
        contentBottomPadding: CGFloat = 12,
        maxControlsHeight: CGFloat? = nil,
        versionStripHeight: CGFloat = 0,
        pinsVersionStrip: Bool = false,
        keyboardOverlap: CGFloat = 0,
        textEntryBehavior: DialTextEntryBehavior = .standard,
        onFocusedTextEntryChanged: ((String?) -> Void)? = nil,
        onMeasuredControlsHeight: ((CGFloat) -> Void)? = nil
    ) {
        self.panel = panel
        self.toolbarBottomPadding = toolbarBottomPadding
        self.contentBottomPadding = contentBottomPadding
        self.maxControlsHeight = maxControlsHeight
        self.versionStripHeight = versionStripHeight
        self.pinsVersionStrip = pinsVersionStrip
        self.keyboardOverlap = keyboardOverlap
        self.textEntryBehavior = textEntryBehavior
        self.onFocusedTextEntryChanged = onFocusedTextEntryChanged
        self.onMeasuredControlsHeight = onMeasuredControlsHeight
    }

    private func captureCurrentVersion() {
        if let data = captureVersion(panel.id) { panel.setThumbnail(data, for: panel.activePresetID) }
    }

    private var controlsShouldScroll: Bool {
        guard measuredControlsContentHeight > 0 else {
            return maxControlsHeight != nil || focusedTextEntryID != nil || keyboardOverlap > 0.5
        }

        return dialDrawerControlsShouldScroll(
            intrinsicContentHeight: measuredControlsContentHeight,
            maxHeight: maxControlsHeight,
            focusedTextEntryID: focusedTextEntryID,
            keyboardOverlap: keyboardOverlap
        )
    }

    private var visibleControlsHeight: CGFloat? {
        guard measuredControlsContentHeight > 0 else {
            return maxControlsHeight
        }

        return dialResolvedDrawerControlsViewportHeight(
            intrinsicContentHeight: measuredControlsContentHeight,
            maxHeight: maxControlsHeight,
            textEntryBehavior: textEntryBehavior,
            focusedTextEntryID: focusedTextEntryID,
            keyboardOverlap: keyboardOverlap
        )
    }

    var body: some View {
        let accordionIDs = dialAccordionIDs(in: panel.controls)

        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                toolbar
                    .padding(.horizontal, dialDrawerContentInset)
                    .padding(.bottom, toolbarBottomPadding)

                if pinsVersionStrip {
                    versionsRow
                        .padding(.horizontal, dialDrawerContentInset)
                        .padding(.bottom, dialVersionsRowBottomPadding)
                    versionStrip
                        .padding(.horizontal, dialDrawerContentInset)
                    versionsDivider
                        .padding(.top, 6 - dialVersionStripTrailingSpace)
                        .padding(.bottom, 6)
                        .padding(.horizontal, dialDrawerContentInset)
                }

                controlsViewport
                    .background {
                        controlsMeasurementView
                    }
            }
            .onPreferenceChange(DialMeasuredHeightKey.self) { newHeight in
                guard abs(measuredControlsContentHeight - newHeight) > 0.5 else {
                    return
                }

                measuredControlsContentHeight = newHeight
                onMeasuredControlsHeight?(newHeight)
            }
            .task(id: panel.id) {
                // Preserve the original thumbnail before a first edit moves to V2.
                if panel.thumbnail(for: panel.activePresetID) == nil {
                    await Task.yield()
                    if !Task.isCancelled { captureCurrentVersion() }
                }
            }
            .onAppear {
                panel.pruneAccordionExpanded(validIDs: accordionIDs)
            }
            .onChange(of: accordionIDs) { _, newValue in
                panel.pruneAccordionExpanded(validIDs: newValue)
            }
            .onChange(of: focusedTextEntryID) { _, newValue in
                onFocusedTextEntryChanged?(newValue)

                guard let newValue else {
                    return
                }

                scrollToFocusedTextEntry(newValue, using: proxy)
            }
            .onChange(of: keyboardOverlap) { _, newValue in
                guard let focusedTextEntryID, newValue > 0.5 else {
                    return
                }

                scrollToFocusedTextEntry(focusedTextEntryID, using: proxy)
            }
        }
    }

    @ViewBuilder
    private var controlsViewport: some View {
        if controlsShouldScroll {
            ScrollView(showsIndicators: false) {
                controlsContent(
                    bottomInset: dialResolvedControlsBottomInset(
                        baseInset: contentBottomPadding,
                        keyboardOverlap: keyboardOverlap,
                        textEntryBehavior: textEntryBehavior,
                        focusedTextEntryID: focusedTextEntryID
                    ),
                    measurement: false
                )
            }
            .frame(height: visibleControlsHeight, alignment: .top)
            .dialKeyboardDismissBehavior()
        } else {
            controlsContent(bottomInset: contentBottomPadding, measurement: false)
        }
    }

    private func controlsContent(bottomInset: CGFloat, measurement: Bool) -> some View {
        VStack(spacing: 6) {
            if !pinsVersionStrip {
                if measurement {
                    Color.clear.frame(height: dialVersionsRowHeight)
                } else {
                    versionsRow
                }
            }
            if versionStripHeight > 0 && !pinsVersionStrip {
                if measurement {
                    Color.clear.frame(height: versionStripHeight)
                } else {
                    versionStrip
                }
            }
            if !pinsVersionStrip {
                // The stack's 6pt spacing puts even gaps above and below it.
                versionsDivider
                    .padding(.top, versionStripHeight > 0 ? -dialVersionStripTrailingSpace : 0)
            }
            controlList(panel.controls, measurement: measurement)
        }
        .padding(.horizontal, dialDrawerContentInset)
        .padding(.bottom, bottomInset)
    }

    private var controlsMeasurementView: some View {
        controlsContent(bottomInset: contentBottomPadding, measurement: true)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .preference(key: DialMeasuredHeightKey.self, value: proxy.size.height)
                }
            }
            .hidden()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var versionStrip: some View {
        DialVersionStrip(panel: panel, height: versionStripHeight, showsHistory: showsHistory,
                         captureCurrent: captureCurrentVersion)
            .id(panel.id)
    }

    /// Save changes and Copy prompt, like web's panel toolbar.
    private var toolbar: some View {
        HStack(spacing: 6) {
            DialCopyAndSaveButtons(panel: panel, client: DialSaveClient.shared)
            DialSpeedButton()
            DialToolsMenu(panel: panel)
        }
            .alert("Couldn't Save Version", isPresented: $showsVersionSaveError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(panel.versionSaveError?.localizedDescription ?? "The model could not be copied.")
            }
            .dialSheet(isPresented: $showsHistory) { DialVersionHistory(panel: panel) }
    }

    /// New version and the grid button, at the top of the versions area like web's gallery row.
    private var versionsRow: some View {
        VStack(spacing: 6) {
            // The hairline between Save/Copy and the versions, as on web.
            Rectangle()
                .fill(DialTheme.border)
                .frame(height: 1)
            versionButtons
        }
    }

    /// The hairline between the versions area and the controls, as on web.
    private var versionsDivider: some View {
        Rectangle()
            .fill(DialTheme.border)
            .frame(height: 1)
    }

    private var versionButtons: some View {
        HStack(spacing: 6) {
            Button {
                captureCurrentVersion()
                showsVersionSaveError = !panel.newVersion()
            } label: {
                HStack(spacing: 8) {
                    DialAddVersionIcon()
                        .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .frame(width: 18, height: 18)
                    Text("New version")
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(DialTheme.textLabel)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .padding(.horizontal, 12)
                .background(DialRowBackground(cornerRadius: 8))
                .transaction(value: panel.presets.isEmpty) { transaction in
                    // Suppress the resize when the preview strip appears or disappears.
                    // During drawer presentation the button must move with the other rows.
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New version")
            .accessibilityValue(panel.nextPresetName)

            if !panel.presets.isEmpty {
                Button {
                    captureCurrentVersion()
                    showsHistory = true
                } label: {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DialTheme.textLabel)
                        .frame(width: 44, height: 44)
                        .background(DialRowBackground(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Browse versions")
                .accessibilityValue(dialActivePresetName(activePresetID: panel.activePresetID,
                                                         presets: panel.presets, baseName: panel.baseVersionName))
                .help("All versions (\(panel.versionItems.count))")
            }

        }
    }

    private func controlList(_ controls: [DialResolvedControl], measurement: Bool) -> some View {
        ForEach(Array(controls.enumerated()), id: \.element.id) { index, control in
            controlView(
                control,
                dividerVisibility: dialSectionDividerVisibility(at: index, in: controls),
                measurement: measurement
            )
            .modifier(DialLockModifier(panel: panel, control: control))
            .modifier(DialShortcutModifier(control: control, shortcut: shortcuts[control.path],
                                            enabled: !measurement && !panel.locked(control.path) && focusedTextEntryID == nil))
            .environment(\.dialMeasuring, measurement)
        }
    }

    private func controlView(
        _ control: DialResolvedControl,
        dividerVisibility: DialSectionDividerVisibility = DialSectionDividerVisibility(
            showsTopDivider: false,
            showsBottomDivider: false
        ),
        measurement: Bool
    ) -> AnyView {
        switch control.kind {
        case let .range(axis, value):
            return AnyView(DialRangeRow(title: control.label, axis: axis, values: value.binding))
        case let .angle(step, value):
            return AnyView(DialAngleRow(title: control.label, step: step, degrees: value.binding) {
                panel.toggleLock(control.path)
            })
        case let .vector(axes, linked, value):
            return AnyView(DialVectorRow(title: control.label, axes: axes, initialLink: linked, values: value.binding))
        case let .anchor(value):
            return AnyView(DialAnchorRow(title: control.label, value: value.binding))
        case let .integer(axis, seed, value):
            return AnyView(DialIntegerRow(title: control.label, axis: axis, seed: seed, value: value.binding))
        case let .progress(duration, loop, value):
            return AnyView(DialProgressRow(title: control.label, duration: duration, loop: loop, value: value.binding).id(panel.activePresetID))
        case let .pad(x, y, initial, value):
            return AnyView(DialPadRow(title: control.label, x: x, y: y, initial: initial, value: value.binding))
        case let .path(size, value):
            return AnyView(DialPathRow(title: control.label, size: size, value: value.binding))
        case let .image(options, value):
            return AnyView(DialImageRow(title: control.label, options: options, value: value.binding))
        case let .monitor(spec):
            return AnyView(DialMonitorRow(title: control.label, spec: spec))
        case let .slider(slider):
            return AnyView(DialSliderRow(title: control.label, slider: slider))
        case let .toggle(toggle):
            return AnyView(DialToggleRow(title: control.label, isOn: Binding(get: toggle.get, set: toggle.set)))
        case let .text(text):
            let focusID = measurement ? nil : dialTextEntryFocusID(for: control.path)
            return AnyView(
                DialTextRow(
                    title: control.label,
                    text: Binding(get: text.get, set: text.set),
                    placeholder: text.placeholder ?? "",
                    focusID: focusID,
                    onFocusChange: focusID.map { id in
                        { isFocused in
                            handleTextEntryFocusChange(isFocused: isFocused, id: id)
                        }
                    }
                )
            )
        case let .color(color):
            let focusID = measurement ? nil : dialTextEntryFocusID(for: control.path)
            return AnyView(
                DialColorRow(
                    title: control.label,
                    hexValue: Binding(get: color.get, set: color.set),
                    allowGradient: color.allowGradient,
                    focusID: focusID,
                    onFocusChange: focusID.map { id in
                        { isFocused in
                            handleTextEntryFocusChange(isFocused: isFocused, id: id)
                        }
                    }
                )
            )
        case let .select(select):
            return AnyView(DialSelectRow(title: control.label, options: select.options, selection: Binding(get: select.get, set: select.set)))
        case let .spring(spring):
            return AnyView(
                DialSpringControl(
                    title: control.label,
                    control: spring,
                    panel: panel, path: control.path,
                    isExpanded: accordionBinding(id: control.id, defaultOpen: true),
                    dividerVisibility: dividerVisibility
                )
            )
        case let .transition(transition):
            let focusID = measurement ? nil : dialBezierTextEntryFocusID(for: control.path)
            return AnyView(
                DialTransitionControl(
                    title: control.label,
                    control: transition,
                    panel: panel, path: control.path,
                    isExpanded: accordionBinding(id: control.id, defaultOpen: true),
                    dividerVisibility: dividerVisibility,
                    bezierFocusID: focusID,
                    onTextEntryFocusChange: focusID.map { id in
                        { isFocused in
                            handleTextEntryFocusChange(isFocused: isFocused, id: id)
                        }
                    }
                )
            )
        case let .group(group):
            return AnyView(
                DialFolderSection(
                    title: control.label,
                    isExpanded: accordionBinding(id: control.id, defaultOpen: !group.collapsed),
                    showsTopDivider: dividerVisibility.showsTopDivider,
                    showsBottomDivider: dividerVisibility.showsBottomDivider,
                    tools: DialToolsMenu(panel: panel, folder: control.path)
                ) {
                    controlList(group.children, measurement: measurement)
                }
            )
        case let .action(action):
            return AnyView(DialActionButton(title: control.label, action: action.trigger))
        }
    }

    private func accordionBinding(id: String, defaultOpen: Bool) -> Binding<Bool> {
        Binding(
            get: { panel.accordionExpanded(for: id, default: defaultOpen) },
            set: { panel.setAccordionExpanded($0, for: id) }
        )
    }

    private func handleTextEntryFocusChange(isFocused: Bool, id: String) {
        if isFocused {
            focusedTextEntryID = id
        } else if focusedTextEntryID == id {
            focusedTextEntryID = nil
        }
    }

    private func scrollToFocusedTextEntry(_ id: String, using proxy: ScrollViewProxy) {
        let target = dialResolvedTextEntryScrollTarget(
            textEntryBehavior: textEntryBehavior,
            focusedTextEntryID: id,
            keyboardOverlap: keyboardOverlap
        )

        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.2)) {
                proxy.scrollTo(id, anchor: target.anchor)
            }
        }
    }
}

struct DialPanelContainer: View {
    @ObservedObject var panel: AnyDialPanelBox
    let defaultOpen: Bool
    let inline: Bool

    @State private var isOpen: Bool
    @StateObject private var keyboardObserver = DialKeyboardObserver()

    init(panel: AnyDialPanelBox, defaultOpen: Bool, inline: Bool) {
        self.panel = panel
        self.defaultOpen = defaultOpen
        self.inline = inline
        self._isOpen = State(initialValue: panel.defaultCollapsed.map { !$0 } ?? (inline || defaultOpen))
    }

    var body: some View {
        Group {
            if inline {
                expandedPanel
            } else if isOpen {
                expandedPanel
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .topTrailing)))
            } else {
                collapsedButton
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isOpen)
        .onAppear {
            if let previous = DialStore.shared.getPanelOpen(panel.id) { isOpen = previous }
            DialStore.shared.didSetInlineOpen(panel.id, open: isOpen)
        }
        .onReceive(DialStore.shared.presentationRequests) { id, open in
            if id == panel.id { isOpen = open }
        }
    }

    private var collapsedButton: some View {
        Button {
            isOpen = true
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DialTheme.textRoot)
                .frame(width: 42, height: 42)
                .background(
                    Circle()
                        .fill(DialTheme.panelBackground)
                )
                .overlay {
                    Circle()
                        .stroke(DialTheme.border, lineWidth: 1)
                }
                .shadow(color: DialTheme.shadow, radius: 18, y: 6)
        }
        .buttonStyle(.plain)
    }

    private var expandedPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)

            if isOpen {
                DialPanelControlsView(
                    panel: panel,
                    versionStripHeight: panel.presets.isEmpty ? 0 : 78,
                    keyboardOverlap: keyboardObserver.overlap
                )
            }
        }
        .frame(width: 280)
        .background {
            DialPanelBackground(cornerRadius: 16)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(DialTheme.border, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: DialTheme.shadow, radius: 22, y: 8)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(panel.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DialTheme.textRoot)
                .lineLimit(1)

            Spacer(minLength: 0)

            if inline {
                Button { DialStore.shared.setPanelOpen(panel.id, open: !isOpen) } label: {
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .frame(width: 28, height: 28)
                }.buttonStyle(.plain).accessibilityLabel(isOpen ? "Collapse" : "Expand")
            } else {
                Button {
                    isOpen = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(DialTheme.textLabel)
                        .frame(width: 24, height: 24)
                        .background(DialRowBackground(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Matches ICON_ADD_PRESET in Josh Puckett's DialKit (src/icons.ts).
private struct DialAddVersionIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (start, end) in [
            (CGPoint(x: 4, y: 6), CGPoint(x: 20, y: 6)),
            (CGPoint(x: 4, y: 12), CGPoint(x: 10, y: 12)),
            (CGPoint(x: 4, y: 18), CGPoint(x: 10, y: 18)),
            (CGPoint(x: 15, y: 15), CGPoint(x: 21, y: 15)),
            (CGPoint(x: 18, y: 12), CGPoint(x: 18, y: 18))
        ] {
            path.move(to: CGPoint(x: rect.minX + start.x / 24 * rect.width, y: rect.minY + start.y / 24 * rect.height))
            path.addLine(to: CGPoint(x: rect.minX + end.x / 24 * rect.width, y: rect.minY + end.y / 24 * rect.height))
        }
        return path
    }
}

struct DialRowBackground: View {
    var cornerRadius: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(DialTheme.surface)
    }
}

private struct DialMeasuredHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// The drawer is attached to the bottom of the screen, so only its top corners are rounded.
private let dialDrawerShape = UnevenRoundedRectangle(
    topLeadingRadius: 24,
    bottomLeadingRadius: 0,
    bottomTrailingRadius: 0,
    topTrailingRadius: 24,
    style: .continuous
)

private struct DialPanelBackground<S: Shape>: View {
    var shape: S

    var body: some View {
        shape
            .fill(DialTheme.panelBackground.opacity(0.94))
            .background(
                shape
                    .fill(.ultraThinMaterial.opacity(0.45))
            )
    }
}

private extension DialPanelBackground where S == RoundedRectangle {
    init(cornerRadius: CGFloat) {
        self.init(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private extension View {
    @ViewBuilder
    func dialTextEntryRowID(_ id: String?) -> some View {
        if let id {
            self.id(id)
        } else {
            self
        }
    }

    @ViewBuilder
    func dialKeyboardDismissBehavior() -> some View {
        #if canImport(UIKit)
        self.scrollDismissesKeyboard(.interactively)
        #else
        self
        #endif
    }

    @ViewBuilder
    func dialWordsAutocapitalization() -> some View {
        #if canImport(UIKit)
        self.textInputAutocapitalization(.words)
        #else
        self
        #endif
    }

    @ViewBuilder
    func dialCharactersAutocapitalization() -> some View {
        #if canImport(UIKit)
        self.textInputAutocapitalization(.characters)
        #else
        self
        #endif
    }
}

private extension DialTextEntryScrollTarget {
    var anchor: UnitPoint {
        switch self {
        case .bottom:
            return .bottom
        case .drawerEditing:
            return .center
        }
    }
}

private func dialFallbackFABAlignment(for position: DialPosition) -> Alignment {
    switch position {
    case .topRight:
        return .topTrailing
    case .topLeft:
        return .topLeading
    case .bottomRight:
        return .bottomTrailing
    case .bottomLeft:
        return .bottomLeading
    }
}

private extension EdgeInsets {
    #if canImport(UIKit)
    var uiEdgeInsets: UIEdgeInsets {
        UIEdgeInsets(top: top, left: leading, bottom: bottom, right: trailing)
    }
    #endif
}

#if canImport(UIKit)
private struct DraggableFABOverlay: UIViewRepresentable {
    let containerSize: CGSize
    let safeAreaInsets: UIEdgeInsets
    let initialPosition: DialPosition
    @Binding var position: CGPoint?
    let isVisible: Bool
    let action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(position: $position, initialPosition: initialPosition, action: action)
    }

    func makeUIView(context: Context) -> FABContainerView {
        let view = FABContainerView()
        view.backgroundColor = .clear

        let fabView = context.coordinator.makeFABView()
        view.fabView = fabView
        view.addSubview(fabView)

        context.coordinator.containerView = view
        context.coordinator.fabView = fabView
        context.coordinator.setVisible(isVisible, animated: false)
        // Place the button again whenever UIKit gives the container its real size. A fresh
        // overlay (after each drawer close) gets no further SwiftUI update once it is sized.
        view.onBoundsChange = { [weak coordinator = context.coordinator] in
            coordinator?.updateLayout()
        }
        return view
    }

    func updateUIView(_ uiView: FABContainerView, context: Context) {
        // The overlay ignores the safe area, so before UIKit sizes it the best guess is the
        // proxy's size plus its insets. The bare proxy size is short by the insets and put
        // the button 96pt too high on an iPhone with a notch.
        let fullSize = CGSize(
            width: containerSize.width + safeAreaInsets.left + safeAreaInsets.right,
            height: containerSize.height + safeAreaInsets.top + safeAreaInsets.bottom
        )
        context.coordinator.containerSize = uiView.bounds.size == .zero ? fullSize : uiView.bounds.size
        context.coordinator.safeAreaInsets = safeAreaInsets
        context.coordinator.initialPosition = initialPosition
        context.coordinator.updateLayout()
        context.coordinator.setVisible(isVisible, animated: true)
    }

    final class Coordinator: NSObject {
        private let diameter: CGFloat = 56
        // 16pt from the side of the screen on every device.
        private let horizontalMargin: CGFloat = 16
        private let topMargin: CGFloat = 8
        private let bottomMargin: CGFloat = 2
        private let position: Binding<CGPoint?>
        private let action: () -> Void

        weak var containerView: FABContainerView?
        weak var fabView: UIView?
        var containerSize: CGSize = .zero
        var safeAreaInsets: UIEdgeInsets = .zero
        var initialPosition: DialPosition
        private var panStartCenter: CGPoint = .zero
        private var currentCenter: CGPoint?
        private var restSize: CGSize = .zero
        private var restInsets: UIEdgeInsets = .zero
        private var isPanning = false
        private var isOpening = false
        /// Set once someone drags the button; until then it always sits at its default spot.
        private var userMoved = false

        init(position: Binding<CGPoint?>, initialPosition: DialPosition, action: @escaping () -> Void) {
            self.position = position
            self.initialPosition = initialPosition
            self.action = action
        }

        func makeFABView() -> UIView {
            let fab = UIView(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
            fab.backgroundColor = UIColor(white: 0.13, alpha: 0.96)
            fab.layer.cornerRadius = diameter / 2
            fab.layer.cornerCurve = .continuous
            fab.layer.borderWidth = 1
            fab.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
            fab.layer.shadowColor = UIColor.black.cgColor
            fab.layer.shadowOpacity = 0.25
            fab.layer.shadowRadius = 16
            fab.layer.shadowOffset = CGSize(width: 0, height: 4)
            fab.layer.shadowPath = UIBezierPath(ovalIn: fab.bounds).cgPath

            let imageView = UIImageView(image: UIImage(systemName: "slider.horizontal.3"))
            imageView.translatesAutoresizingMaskIntoConstraints = false
            imageView.tintColor = .white
            imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
            fab.addSubview(imageView)

            NSLayoutConstraint.activate([
                imageView.centerXAnchor.constraint(equalTo: fab.centerXAnchor),
                imageView.centerYAnchor.constraint(equalTo: fab.centerYAnchor)
            ])

            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            tap.require(toFail: pan)
            fab.addGestureRecognizer(tap)
            fab.addGestureRecognizer(pan)

            return fab
        }

        func updateLayout() {
            guard let fabView, !isOpening else { return }
            fabView.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            fabView.layer.shadowPath = UIBezierPath(ovalIn: fabView.bounds).cgPath
            let liveSize = resolvedContainerSize()
            containerSize = liveSize

            // Lay the button out against the roomiest container seen at this width. Opening the
            // drawer briefly shrinks the usable area (a larger bottom inset or a shorter
            // container); following that would push the button up and leave it there.
            let sizeChanged = restSize.width != liveSize.width
            if sizeChanged
                || liveSize.height - safeAreaInsets.bottom > restSize.height - restInsets.bottom {
                let top = sizeChanged ? safeAreaInsets.top : min(restInsets.top, safeAreaInsets.top)
                restSize = liveSize
                restInsets = safeAreaInsets
                restInsets.top = top
            }

            let base: CGPoint
            if userMoved, let currentCenter {
                base = currentCenter
            } else if let saved = position.wrappedValue {
                base = saved
            } else {
                base = dialDefaultFABCenter(
                    for: initialPosition,
                    in: restSize,
                    safeAreaInsets: restInsets,
                    diameter: diameter,
                    horizontalMargin: horizontalMargin,
                    topMargin: topMargin,
                    bottomMargin: bottomMargin
                )
            }
            let targetCenter = dialClampedFABCenter(
                base,
                in: restSize,
                safeAreaInsets: restInsets,
                diameter: diameter,
                horizontalMargin: horizontalMargin,
                topMargin: topMargin,
                bottomMargin: bottomMargin
            )
            if !isPanning && distance(from: fabView.center, to: targetCenter) > 0.5 {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                fabView.center = targetCenter
                CATransaction.commit()
            }

            if !isPanning { currentCenter = targetCenter }
        }

        private var isVisible: Bool?

        /// Fades the button in UIKit with `.allowUserInteraction`, so a tap during the fade-in
        /// lands. (A SwiftUI opacity transition on a UIKit view blocks touches until it ends.)
        func setVisible(_ visible: Bool, animated: Bool) {
            guard let fabView, let containerView, visible != isVisible else { return }
            isVisible = visible
            containerView.isUserInteractionEnabled = visible
            if visible {
                isOpening = false
                updateLayout()
            }
            let changes = { fabView.alpha = visible ? 1 : 0 }
            guard animated else {
                changes()
                return
            }
            UIView.animate(
                withDuration: visible ? 0.2 : 0.16,
                delay: 0,
                options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut],
                animations: changes
            )
        }

        @objc private func handleTap() {
            // The drawer is about to replace the button; keep it exactly where it was tapped.
            isOpening = true
            action()
        }

        @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let fabView, let containerView else { return }

            let translation = recognizer.translation(in: containerView)
            let effectiveContainerSize = restSize == .zero ? resolvedContainerSize(using: containerView) : restSize

            switch recognizer.state {
            case .began:
                isPanning = true
                userMoved = true
                panStartCenter = fabView.center
                currentCenter = fabView.center
                animateDragging(true, on: fabView)

            case .changed:
                let nextCenter = dialClampedFABCenter(
                    CGPoint(x: panStartCenter.x + translation.x, y: panStartCenter.y + translation.y),
                    in: effectiveContainerSize,
                    safeAreaInsets: restInsets,
                    diameter: diameter,
                    horizontalMargin: horizontalMargin,
                    topMargin: topMargin,
                    bottomMargin: bottomMargin
                )
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                fabView.center = nextCenter
                CATransaction.commit()
                currentCenter = nextCenter

            case .ended, .cancelled, .failed:
                // The button stays where it was dropped, only kept on screen.
                let finalCenter = dialClampedFABCenter(
                    CGPoint(x: panStartCenter.x + translation.x, y: panStartCenter.y + translation.y),
                    in: effectiveContainerSize,
                    safeAreaInsets: restInsets,
                    diameter: diameter,
                    horizontalMargin: horizontalMargin,
                    topMargin: topMargin,
                    bottomMargin: bottomMargin
                )
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                fabView.center = finalCenter
                CATransaction.commit()
                currentCenter = finalCenter
                isPanning = false
                DispatchQueue.main.async {
                    self.position.wrappedValue = finalCenter
                }
                animateDragging(false, on: fabView)

            default:
                break
            }
        }

        private func animateDragging(_ dragging: Bool, on view: UIView) {
            UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
                view.transform = dragging ? CGAffineTransform(scaleX: 1.24, y: 1.24) : .identity
                view.layer.shadowOpacity = dragging ? 0.68 : 0.25
                view.layer.shadowRadius = dragging ? 28 : 16
                view.layer.shadowOffset = dragging ? .zero : CGSize(width: 0, height: 4)
            }
        }

        private func resolvedContainerSize(using view: UIView? = nil) -> CGSize {
            let liveSize = view?.bounds.size ?? containerView?.bounds.size ?? .zero
            return liveSize == .zero ? containerSize : liveSize
        }

        private func distance(from lhs: CGPoint, to rhs: CGPoint) -> CGFloat {
            hypot(lhs.x - rhs.x, lhs.y - rhs.y)
        }
    }
}

private final class FABContainerView: UIView {
    weak var fabView: UIView?
    var onBoundsChange: (() -> Void)?
    private var lastLaidOutSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastLaidOutSize else { return }
        lastLaidOutSize = bounds.size
        onBoundsChange?()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let fabView else { return false }
        let hitFrame = fabView.frame.insetBy(dx: -24, dy: -24)
        return hitFrame.contains(point)
    }
}
#endif

private struct DialFolderSection<Content: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    let showsTopDivider: Bool
    let showsBottomDivider: Bool
    let content: Content
    let tools: DialToolsMenu?

    @State private var measuredContentHeight: CGFloat?

    init(
        title: String,
        isExpanded: Binding<Bool>,
        showsTopDivider: Bool = false,
        showsBottomDivider: Bool = false,
        tools: DialToolsMenu? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self._isExpanded = isExpanded
        self.showsTopDivider = showsTopDivider
        self.showsBottomDivider = showsBottomDivider
        self.tools = tools
        self.content = content()
    }

    private var folderAnimation: Animation {
        .spring(response: 0.35, dampingFraction: 0.9)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(folderAnimation) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DialTheme.textSection)

                        Spacer(minLength: 0)

                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DialTheme.textLabel.opacity(0.8))
                            .rotationEffect(.degrees(isExpanded ? 0 : 180))
                    }
                    .frame(height: 36)
                }
                .buttonStyle(.plain)
                tools
            }

            VStack(spacing: 6) {
                content
            }
            .padding(.bottom, 10)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .preference(key: DialFolderContentHeightKey.self, value: proxy.size.height)
                }
            }
            .transformEnvironment(\.dialFolderExpanded) { $0 = $0 && isExpanded }
            .frame(height: isExpanded ? measuredContentHeight : 0, alignment: .top)
            .clipped()
            .opacity(isExpanded ? 1 : 0)
            .allowsHitTesting(isExpanded)
            .accessibilityHidden(!isExpanded)
            .animation(folderAnimation, value: isExpanded)
            .animation(folderAnimation, value: measuredContentHeight)
        }
        .onPreferenceChange(DialFolderContentHeightKey.self) { newHeight in
            guard abs((measuredContentHeight ?? 0) - newHeight) > 0.5 else {
                return
            }

            measuredContentHeight = newHeight
        }
        .overlay(alignment: .top) {
            if showsTopDivider {
                Rectangle()
                    .fill(DialTheme.borderSoft)
                    .frame(height: 1)
            }
        }
        .overlay(alignment: .bottom) {
            if showsBottomDivider {
                Rectangle()
                    .fill(DialTheme.borderSoft)
                    .frame(height: 1)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct DialFolderContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct DialSegmentOption<Value: Hashable>: Identifiable {
    let value: Value
    let label: String

    var id: String { label }
}

private struct DialSegmentedControl<Value: Hashable>: View {
    let options: [DialSegmentOption<Value>]
    @Binding var selection: Value

    var body: some View {
        GeometryReader { proxy in
            let segmentWidth = proxy.size.width / CGFloat(max(options.count, 1))
            let selectedIndex = CGFloat(options.firstIndex(where: { $0.value == selection }) ?? 0)

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.clear)

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(DialTheme.surfaceActive)
                    .frame(width: max(segmentWidth - 4, 0), height: proxy.size.height - 4)
                    .offset(x: selectedIndex * segmentWidth + 2)

                HStack(spacing: 0) {
                    ForEach(options) { option in
                        Button {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) {
                                selection = option.value
                            }
                        } label: {
                            Text(option.label)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(selection == option.value ? Color.primary.opacity(0.82) : DialTheme.textLabel)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
            }
        }
        .frame(width: CGFloat(max(options.count, 2)) * 56, height: 32)
        .background(DialRowBackground(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct DialSegmentedRow<Value: Hashable>: View {
    let title: String
    let options: [DialSegmentOption<Value>]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DialTheme.textLabel)

            Spacer(minLength: 8)

            DialSegmentedControl(options: options, selection: $selection)
        }
        .frame(height: 36)
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .background(DialRowBackground(cornerRadius: 8))
    }
}

private struct DialToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        DialSegmentedRow(
            title: title,
            options: [
                .init(value: false, label: "Off"),
                .init(value: true, label: "On")
            ],
            selection: $isOn
        )
    }
}

private struct DialSelectRow: View {
    let title: String
    let options: [DialOption]
    @Binding var selection: String

    private var selectedLabel: String {
        options.first(where: { $0.value == selection })?.label ?? selection
    }

    var body: some View {
        Menu {
            ForEach(options) { option in
                Button(option.label) {
                    selection = option.value
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DialTheme.textLabel)

                Spacer(minLength: 10)

                Text(selectedLabel)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DialTheme.textLabel)
                    .lineLimit(1)

                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DialTheme.textLabel.opacity(0.7))
            }
            .frame(height: 36)
            .padding(.horizontal, 12)
            .background(DialRowBackground(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(options.isEmpty)
    }
}

private struct DialTextRow: View {
    let title: String
    @Binding var text: String
    let placeholder: String
    let focusID: String?
    let onFocusChange: ((Bool) -> Void)?

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DialTheme.textLabel)

            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(1...5)
                .dialWordsAutocapitalization()
                .multilineTextAlignment(.trailing)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DialTheme.textLabel)
                .tint(.primary)
                .focused($isFocused)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 36)
        .padding(.horizontal, 12)
        .background(DialRowBackground(cornerRadius: 8))
        .dialTextEntryRowID(focusID)
        .onChange(of: isFocused) { _, newValue in
            onFocusChange?(newValue)
        }
    }
}

private struct DialColorRow: View {
    let title: String
    @Binding var hexValue: String
    let allowGradient: Bool
    @State private var editingFill = false
    let focusID: String?
    let onFocusChange: ((Bool) -> Void)?

    @State private var draft: String
    @FocusState private var isFocused: Bool

    init(title: String, hexValue: Binding<String>, allowGradient: Bool, focusID: String? = nil, onFocusChange: ((Bool) -> Void)? = nil) {
        self.title = title
        self._hexValue = hexValue
        self.allowGradient = allowGradient
        self.focusID = focusID
        self.onFocusChange = onFocusChange
        self._draft = State(initialValue: hexValue.wrappedValue)
    }

    private var showsFillSummary: Bool { !isFocused && hexValue.lowercased().contains("-gradient(") }

    private var pickerBinding: Binding<Color> {
        Binding {
            dialColor(from: hexValue) ?? .white
        } set: { newColor in
            if let hex = dialHexString(from: newColor, prefersAlphaOutput: dialHexUsesExplicitAlpha(hexValue)) {
                hexValue = hex
                draft = hex
            }
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DialTheme.textLabel)

            Spacer(minLength: 8)

            TextField("#FFFFFF", text: $draft)
                .disableAutocorrection(true)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .frame(maxWidth: 170)
                .focused($isFocused)
                .foregroundStyle(showsFillSummary ? Color.clear : DialTheme.textLabel)
                .overlay(alignment: .trailing) {
                    if showsFillSummary, let fill = DialFill(hexValue) {
                        Text("\(fill.mode.rawValue.capitalized) · \(fill.stops.count) stops")
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(DialTheme.textLabel)
                            .allowsHitTesting(false)
                    }
                }
                .onChange(of: hexValue) { _, newValue in
                    draft = newValue
                }
                .onSubmit(commitDraft)

            if allowGradient || !dialIsValidHexColor(hexValue) {
                Button { editingFill = true } label: {
                    DialFillPreview(css: hexValue).frame(width: 32, height: 24)
                        .clipShape(.rect(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DialTheme.border))
                }.buttonStyle(.plain).accessibilityLabel("Edit " + title)
                .dialSheet(isPresented: $editingFill) {
                    DialFillEditor(title: title, value: $hexValue, allowGradient: allowGradient)
                }
            } else {
                #if canImport(UIKit)
                DialColorWellButton(selection: pickerBinding)
                #else
                ColorPicker("", selection: pickerBinding, supportsOpacity: true).labelsHidden()
                #endif
            }
        }
        .frame(height: 36)
        .padding(.horizontal, 12)
        .background(DialRowBackground(cornerRadius: 8))
        .dialTextEntryRowID(focusID)
        .onChange(of: isFocused) { _, newValue in
            if !newValue { commitDraft() }
            onFocusChange?(newValue)
        }
    }

    private func commitDraft() {
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if dialIsValidHexColor("#" + text) { text = "#" + text }
        if let fill = DialFill(text), allowGradient || fill.mode == .solid { hexValue = text }
        draft = hexValue
    }
}

#if canImport(UIKit)
/// A color well that slides the system color picker up from the bottom in a sheet.
///
/// SwiftUI's `ColorPicker` shows the picker as a popover that iOS turns into a sheet on iPhone,
/// and that popover lets touches on the drawer behind it pass through: a tap on the drawer above
/// the picker reached the drawer's controls and left the picker open. This presents the same
/// picker from UIKit as a page sheet, the same size and motion as before, whose dimmed
/// background takes the tap: one tap outside closes it and nothing underneath reacts.
private struct DialColorWellButton: View {
    @Binding var selection: Color
    @State private var presenter = DialColorPickerPresenter()

    var body: some View {
        Button {
            presenter.onChange = { selection = Color(uiColor: $0) }
            presenter.present(color: UIColor(selection))
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                            center: .center
                        ),
                        lineWidth: 3
                    )
                Circle()
                    .fill(selection)
                    .padding(4.5)
            }
            .frame(width: 24, height: 24)
            // Same 24pt size as the system well, with a little extra room to tap.
            .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Color")
        .background(DialPresentationAnchor(presenter: presenter))
    }
}

/// Finds the view controller to present from, through a view placed behind the well.
private struct DialPresentationAnchor: UIViewRepresentable {
    let presenter: DialColorPickerPresenter

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        presenter.anchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        presenter.anchor = view
    }
}

private final class DialColorPickerPresenter: NSObject, UIColorPickerViewControllerDelegate {
    weak var anchor: UIView?
    var onChange: ((UIColor) -> Void)?

    /// The old picker's height: 654pt of the 791pt a sheet can use on an 874pt iPhone screen,
    /// so its top sat 220pt below the top of the screen.
    private static let sheetFractionOfScreen: CGFloat = 654.0 / 791.0

    func present(color: UIColor) {
        guard var top = anchor?.window?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed {
            top = next
        }
        guard !(top is UIColorPickerViewController) else { return }

        let picker = UIColorPickerViewController()
        picker.supportsAlpha = true
        picker.selectedColor = color
        // SwiftUI's ColorPicker showed no "Colors" title; match it.
        picker.title = ""
        picker.delegate = self
        picker.modalPresentationStyle = .pageSheet
        if let sheet = picker.sheetPresentationController {
            let fraction = Self.sheetFractionOfScreen
            sheet.detents = [
                .custom(identifier: .init("dialColorPicker")) { context in
                    context.maximumDetentValue * fraction
                },
                .large()
            ]
            // Dim everything behind the sheet so a tap outside closes it instead of reaching
            // the drawer.
            sheet.largestUndimmedDetentIdentifier = nil
        }
        top.present(picker, animated: true)
    }

    func colorPickerViewController(
        _ viewController: UIColorPickerViewController,
        didSelect color: UIColor,
        continuously: Bool
    ) {
        // Live, like the system well: the design updates while the color is dragged.
        onChange?(color)
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        if viewController.presentingViewController != nil, !viewController.isBeingDismissed {
            viewController.dismiss(animated: true)
        }
    }
}

private struct DialSliderInteractionSurface: UIViewRepresentable {
    let onTouchBegan: () -> Void
    let onPanBegan: (CGSize, CGRect) -> Void
    let onPanChanged: (CGSize, CGRect) -> Void
    let onPanEnded: () -> Void

    func makeUIView(context: Context) -> DialSliderInteractionView {
        DialSliderInteractionView()
    }

    func updateUIView(_ uiView: DialSliderInteractionView, context: Context) {
        uiView.onTouchBegan = onTouchBegan
        uiView.onPanBegan = onPanBegan
        uiView.onPanChanged = onPanChanged
        uiView.onPanEnded = onPanEnded
    }
}

private final class DialSliderInteractionView: UIView, UIGestureRecognizerDelegate {
    var onTouchBegan: (() -> Void)?
    var onPanBegan: ((CGSize, CGRect) -> Void)?
    var onPanChanged: ((CGSize, CGRect) -> Void)?
    var onPanEnded: (() -> Void)?

    private lazy var panRecognizer: DialHorizontalIntentPanGestureRecognizer = {
        let recognizer = DialHorizontalIntentPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        recognizer.onTouchBegan = { [weak self] in
            self?.onTouchBegan?()
        }
        recognizer.onTouchEnded = { [weak self] in
            self?.onPanEnded?()
        }
        recognizer.delegate = self
        return recognizer
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        addGestureRecognizer(panRecognizer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handlePan(_ recognizer: DialHorizontalIntentPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            onPanBegan?(recognizer.translation, bounds)
        case .changed:
            onPanChanged?(recognizer.translation, bounds)
        case .ended, .cancelled:
            onPanEnded?()
        default:
            break
        }
    }
}

private final class DialHorizontalIntentPanGestureRecognizer: UIGestureRecognizer {
    var onTouchBegan: (() -> Void)?
    var onTouchEnded: (() -> Void)?

    private(set) var currentLocation: CGPoint = .zero
    var translation: CGSize {
        CGSize(width: currentLocation.x - startLocation.x, height: currentLocation.y - startLocation.y)
    }

    private var startLocation: CGPoint = .zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, let touch = touches.first, touches.count == 1 else {
            state = .failed
            return
        }

        let location = touch.location(in: view)
        startLocation = location
        currentLocation = location
        onTouchBegan?()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let view else {
            state = .failed
            return
        }

        currentLocation = touch.location(in: view)

        switch state {
        case .possible:
            let translation = CGSize(
                width: currentLocation.x - startLocation.x,
                height: currentLocation.y - startLocation.y
            )

            switch dialResolveSliderGestureDisposition(translation: translation) {
            case .undecided:
                break
            case .slider:
                state = .began
            case .scroll:
                onTouchEnded?()
                state = .failed
            }
        case .began, .changed:
            // A custom recognizer only sends its action when its state is set, so set
            // .changed on every move. Otherwise the slider would only update on release.
            state = .changed
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first, let view {
            currentLocation = touch.location(in: view)
        }

        switch state {
        case .began, .changed:
            state = .ended
        default:
            onTouchEnded?()
            state = .failed
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouchEnded?()
        state = (state == .began || state == .changed) ? .cancelled : .failed
    }

    override func reset() {
        currentLocation = .zero
        startLocation = .zero
    }
}
#endif

struct DialSliderRow: View {
    let title: String
    let slider: DialResolvedSlider
    /// The value when the parent built this row. Stored, not read through `slider.get`,
    /// so SwiftUI sees the row change on every tick. With only the closures as inputs it
    /// can treat the row as unchanged and skip redrawing it until the drag ends.
    private let value: Double

    @State private var typing = false
    @State private var input = ""
    @State private var isInteracting = false
    @State private var interactionStartValue: Double?
    @State private var lastHapticValue: Double?
    #if canImport(UIKit)
    @State private var feedbackGenerator: UISelectionFeedbackGenerator?
    #endif

    init(title: String, slider: DialResolvedSlider) {
        self.title = title
        self.slider = slider
        self.value = slider.get()
    }

    private var progress: CGFloat {
        guard slider.range.upperBound > slider.range.lowerBound else { return 0 }
        guard value.isFinite else { return 0 }
        return min(1, max(0, (value - slider.range.lowerBound) / (slider.range.upperBound - slider.range.lowerBound)))
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)

            ZStack(alignment: .leading) {
                DialRowBackground(cornerRadius: 8)

                HStack(spacing: 0) {
                    ForEach(0..<11, id: \.self) { _ in
                        Capsule()
                            .fill(Color.primary.opacity(isInteracting ? 0.15 : 0))
                            .frame(width: 1, height: 8)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 8)

                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(isInteracting ? 0.14 : 0.10))
                    .frame(width: width * progress)

                if let original = slider.original, original != value, slider.range.upperBound > slider.range.lowerBound {
                    let fraction = (original - slider.range.lowerBound) / (slider.range.upperBound - slider.range.lowerBound)
                    Capsule().fill(Color.primary.opacity(0.42)).frame(width: 1, height: 6)
                        .offset(x: max(4, min(width-4, fraction*width)), y: 13)
                }

                let nearLabel = width * progress < CGFloat(title.count) * 7.5 + 14 || width * (1 - progress) < CGFloat(formattedValue.count) * 8 + 12
                Capsule().fill(Color.primary.opacity(0.8))
                    .frame(width: 3, height: nearLabel ? 6 : 20)
                    .offset(x: min(width - 7, max(width * progress - 2, 5)), y: nearLabel ? 12 : 0)

                HStack(spacing: 12) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DialTheme.textLabel)

                    Spacer(minLength: 0)

                    Text(formattedValue)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(isInteracting ? Color.primary : DialTheme.textLabel)
                }
                .padding(.horizontal, 10)
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            #if canImport(UIKit)
            .overlay {
                DialSliderInteractionSurface(
                    onTouchBegan: {
                        beginInteraction()
                    },
                    onPanBegan: { translation, bounds in
                        beginInteraction()
                        updateValue(translation: translation.width, width: bounds.width)
                    },
                    onPanChanged: { translation, bounds in
                        if !isInteracting {
                            beginInteraction()
                        }
                        updateValue(translation: translation.width, width: bounds.width)
                    },
                    onPanEnded: {
                        endInteraction()
                    }
                )
            }
            #else
            .gesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { gesture in
                        guard dialResolveSliderGestureDisposition(translation: gesture.translation) == .slider else {
                            return
                        }

                        if !isInteracting {
                            beginInteraction()
                        }
                        updateValue(translation: gesture.translation.width, width: width)
                    }
                    .onEnded { _ in
                        endInteraction()
                    }
            )
            #endif
        }
        .frame(height: 36)
        .onTapGesture { input = dialFormattedNumber(value, step: slider.step); typing = true }
        .accessibilityElement(children: .ignore)
        .focusable()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .home, .end, .return]) { press in
            if press.key == .return {
                input = dialFormattedNumber(value, step: slider.step)
                typing = true
            } else if press.key == .home { slider.set(slider.range.lowerBound) }
            else if press.key == .end { slider.set(slider.range.upperBound) }
            else {
                let offset = press.key == .leftArrow || press.key == .downArrow ? -slider.step : slider.step
                slider.set(min(slider.range.upperBound, max(slider.range.lowerBound, value + offset * (press.modifiers.contains(.shift) ? 10 : 1))))
            }
            return .handled
        }
        .accessibilityLabel(title)
        .accessibilityValue(formattedValue)
        .accessibilityAdjustableAction { direction in
            slider.set(min(slider.range.upperBound, max(slider.range.lowerBound, value + (direction == .increment ? slider.step : -slider.step))))
        }
        .alert(title, isPresented: $typing) {
            TextField(title, text: $input)
            Button("Set") {
                if let number = Double(input), number.isFinite { slider.set(dialRound(number, step: slider.step, within: slider.range)) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var formattedValue: String {
        if let unit = slider.unit {
            return "\(value.formatted(step: slider.step))\(unit)"
        }
        return value.formatted(step: slider.step)
    }

    private func updateValue(translation: CGFloat, width: CGFloat) {
        let snapped = dialSliderValueByApplyingTranslation(
            translation,
            width: width,
            initialValue: interactionStartValue ?? value,
            range: slider.range,
            step: slider.step
        )

        if dialShouldEmitSliderHaptic(previousValue: lastHapticValue, nextValue: snapped) {
            #if canImport(UIKit)
            feedbackGenerator?.selectionChanged()
            feedbackGenerator?.prepare()
            #endif
        }

        lastHapticValue = snapped
        slider.set(snapped)
    }

    private func beginInteraction() {
        guard !isInteracting else {
            return
        }

        isInteracting = true
        interactionStartValue = value
        lastHapticValue = value
        #if canImport(UIKit)
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        feedbackGenerator = generator
        #endif
    }

    private func endInteraction() {
        guard isInteracting else {
            return
        }

        isInteracting = false
        interactionStartValue = nil
        lastHapticValue = nil
        #if canImport(UIKit)
        feedbackGenerator = nil
        #endif
    }
}

private struct DialActionButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(DialTheme.textLabel)
            .frame(height: 36)
            .padding(.horizontal, 12)
            .background(DialRowBackground(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

private struct DialSpringControl: View {
    let title: String
    let control: DialResolvedSpring
    @ObservedObject var panel: AnyDialPanelBox
    let path: String
    @State private var savedModes: [DialSpringEditorMode: DialSpring] = [:]
    @Binding var isExpanded: Bool
    let dividerVisibility: DialSectionDividerVisibility

    var body: some View {
        DialFolderSection(
            title: title,
            isExpanded: $isExpanded,
            showsTopDivider: dividerVisibility.showsTopDivider,
            showsBottomDivider: dividerVisibility.showsBottomDivider
        ) {
            SpringVisualization(spring: control.get())
                .frame(height: 140)

            DialSegmentedRow(
                title: "Type",
                options: DialSpringEditorMode.allCases.map { .init(value: $0, label: $0.label) },
                selection: Binding(
                    get: { control.get().editorMode },
                    set: { mode in
                        let old = control.get()
                        savedModes[old.editorMode] = old
                        if let previous = savedModes[mode] { control.set(previous); return }
                        switch mode {
                        case .simple:
                            control.set(control.get().updatingTime())
                        case .advanced:
                            control.set(control.get().updatingPhysics())
                        }
                    }
                )
            )

            switch control.get() {
            case let .time(duration, bounce):
                DialSliderRow(title: "Duration", slider: slider(range: 0.1...1, step: 0.05, unit: "s", get: { duration }, set: { control.set(control.get().updatingTime(duration: $0)) }))
                    .modifier(DialFieldLock(panel: panel, path: path + ".duration", title: "Duration"))
                DialSliderRow(title: "Bounce", slider: slider(range: 0...1, step: 0.05, get: { bounce }, set: { control.set(control.get().updatingTime(bounce: $0)) }))
                    .modifier(DialFieldLock(panel: panel, path: path + ".bounce", title: "Bounce"))
            case let .physics(stiffness, damping, mass):
                DialSliderRow(title: "Stiffness", slider: slider(range: 1...1000, step: 1, get: { stiffness }, set: { control.set(control.get().updatingPhysics(stiffness: $0)) }))
                    .modifier(DialFieldLock(panel: panel, path: path + ".stiffness", title: "Stiffness"))
                DialSliderRow(title: "Damping", slider: slider(range: 1...100, step: 1, get: { damping }, set: { control.set(control.get().updatingPhysics(damping: $0)) }))
                    .modifier(DialFieldLock(panel: panel, path: path + ".damping", title: "Damping"))
                DialSliderRow(title: "Mass", slider: slider(range: 0.1...10, step: 0.1, get: { mass }, set: { control.set(control.get().updatingPhysics(mass: $0)) }))
                    .modifier(DialFieldLock(panel: panel, path: path + ".mass", title: "Mass"))
            }
        }
    }
}

struct DialTransitionControl: View {
    let title: String
    let control: DialResolvedTransition
    @ObservedObject var panel: AnyDialPanelBox
    let path: String
    @State private var savedModes: [DialTransitionMode: DialTransition] = [:]
    @Binding var isExpanded: Bool
    let dividerVisibility: DialSectionDividerVisibility
    let bezierFocusID: String?
    let onTextEntryFocusChange: ((Bool) -> Void)?

    var body: some View {
        DialFolderSection(
            title: title,
            isExpanded: $isExpanded,
            showsTopDivider: dividerVisibility.showsTopDivider,
            showsBottomDivider: dividerVisibility.showsBottomDivider
        ) {
            switch control.get() {
            case let .easing(_, bezier):
                EasingVisualization(bezier: bezier, set: setBezier)
                    .frame(height: 140)
            case let .spring(spring):
                SpringVisualization(spring: spring)
                    .frame(height: 140)
            }

            DialSegmentedRow(
                title: "Type",
                options: DialTransitionMode.allCases.map { .init(value: $0, label: $0.label) },
                selection: Binding(
                    get: { control.get().mode },
                    set: { mode in
                        let old = control.get()
                        savedModes[old.mode] = old
                        control.set(savedModes[mode] ?? old.switching(to: mode))
                    }
                )
            )

            switch control.get() {
            case let .easing(duration, bezier):
                DialSliderRow(title: "x1", slider: slider(range: 0...1, step: 0.01, get: { bezier.x1 }, set: { updateBezier(x1: $0) }))
                    .modifier(DialFieldLock(panel: panel, path: path + ".x1", title: "x1"))
                DialSliderRow(title: "y1", slider: slider(range: -1...2, step: 0.01, get: { bezier.y1 }, set: { updateBezier(y1: $0) }))
                    .modifier(DialFieldLock(panel: panel, path: path + ".y1", title: "y1"))
                DialSliderRow(title: "x2", slider: slider(range: 0...1, step: 0.01, get: { bezier.x2 }, set: { updateBezier(x2: $0) }))
                    .modifier(DialFieldLock(panel: panel, path: path + ".x2", title: "x2"))
                DialSliderRow(title: "y2", slider: slider(range: -1...2, step: 0.01, get: { bezier.y2 }, set: { updateBezier(y2: $0) }))
                    .modifier(DialFieldLock(panel: panel, path: path + ".y2", title: "y2"))
                DialSliderRow(title: "Duration", slider: slider(range: 0.1...2, step: 0.05, unit: "s", get: { duration }, set: { updateDuration($0) }))
                    .modifier(DialFieldLock(panel: panel, path: path + ".duration", title: "Duration"))
                DialBezierRow(
                    bezier: bezier,
                    focusID: bezierFocusID,
                    onFocusChange: onTextEntryFocusChange
                ) { newBezier in
                    setBezier(newBezier)
                }
            case let .spring(spring):
                switch spring {
                case let .time(duration, bounce):
                    DialSliderRow(title: "Duration", slider: slider(range: 0.1...1, step: 0.05, unit: "s", get: { duration }, set: { updateSpringTime(duration: $0) }))
                        .modifier(DialFieldLock(panel: panel, path: path + ".duration", title: "Duration"))
                    DialSliderRow(title: "Bounce", slider: slider(range: 0...1, step: 0.05, get: { bounce }, set: { updateSpringTime(bounce: $0) }))
                        .modifier(DialFieldLock(panel: panel, path: path + ".bounce", title: "Bounce"))
                case let .physics(stiffness, damping, mass):
                    DialSliderRow(title: "Stiffness", slider: slider(range: 1...1000, step: 10, get: { stiffness }, set: { updateSpringPhysics(stiffness: $0) }))
                        .modifier(DialFieldLock(panel: panel, path: path + ".stiffness", title: "Stiffness"))
                    DialSliderRow(title: "Damping", slider: slider(range: 1...100, step: 1, get: { damping }, set: { updateSpringPhysics(damping: $0) }))
                        .modifier(DialFieldLock(panel: panel, path: path + ".damping", title: "Damping"))
                    DialSliderRow(title: "Mass", slider: slider(range: 0.1...10, step: 0.1, get: { mass }, set: { updateSpringPhysics(mass: $0) }))
                        .modifier(DialFieldLock(panel: panel, path: path + ".mass", title: "Mass"))
                }
            }
        }
    }

    private func setBezier(_ value: DialBezier) {
        updateBezier(x1: value.x1, y1: value.y1, x2: value.x2, y2: value.y2)
    }

    private func updateDuration(_ duration: Double) {
        if case let .easing(_, bezier) = control.get() {
            control.set(.easing(duration: duration, bezier: bezier))
        }
    }

    private func updateBezier(x1: Double? = nil, y1: Double? = nil, x2: Double? = nil, y2: Double? = nil) {
        guard case let .easing(duration, bezier) = control.get() else { return }
        control.set(
            .easing(
                duration: duration,
                bezier: DialBezier(
                    x1: panel.locked(path + ".x1") ? bezier.x1 : x1 ?? bezier.x1,
                    y1: panel.locked(path + ".y1") ? bezier.y1 : y1 ?? bezier.y1,
                    x2: panel.locked(path + ".x2") ? bezier.x2 : x2 ?? bezier.x2,
                    y2: panel.locked(path + ".y2") ? bezier.y2 : y2 ?? bezier.y2
                )
            )
        )
    }

    private func updateSpringTime(duration: Double? = nil, bounce: Double? = nil) {
        switch control.get() {
        case .easing:
            break
        case let .spring(spring):
            control.set(.spring(spring.updatingTime(duration: duration, bounce: bounce)))
        }
    }

    private func updateSpringPhysics(stiffness: Double? = nil, damping: Double? = nil, mass: Double? = nil) {
        switch control.get() {
        case .easing:
            break
        case let .spring(spring):
            control.set(.spring(spring.updatingPhysics(stiffness: stiffness, damping: damping, mass: mass)))
        }
    }
}

private struct DialBezierRow: View {
    let bezier: DialBezier
    let focusID: String?
    let onFocusChange: ((Bool) -> Void)?
    let onChange: (DialBezier) -> Void

    @State private var draft: String
    @FocusState private var isFocused: Bool

    init(
        bezier: DialBezier,
        focusID: String? = nil,
        onFocusChange: ((Bool) -> Void)? = nil,
        onChange: @escaping (DialBezier) -> Void
    ) {
        self.bezier = bezier
        self.focusID = focusID
        self.onFocusChange = onFocusChange
        self.onChange = onChange
        self._draft = State(initialValue: Self.format(bezier))
    }

    var body: some View {
        HStack(spacing: 12) {
            Text("Bezier")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DialTheme.textLabel)

            TextField("0.25, 0.1, 0.25, 1", text: $draft)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(DialTheme.textLabel)
                .focused($isFocused)
                .onSubmit(commit)
                .onChange(of: Self.format(bezier)) { _, newValue in
                    guard !isFocused else { return }
                    draft = newValue
                }
        }
        .frame(height: 36)
        .padding(.horizontal, 12)
        .background(DialRowBackground(cornerRadius: 8))
        .dialTextEntryRowID(focusID)
        .onChange(of: isFocused) { _, newValue in
            onFocusChange?(newValue)
        }
    }

    private func commit() {
        let parts = draft.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 4,
              let x1 = parts[0],
              let y1 = parts[1],
              let x2 = parts[2],
              let y2 = parts[3] else {
            draft = Self.format(bezier)
            return
        }
        onChange(DialBezier(x1: x1, y1: y1, x2: x2, y2: y2))
        draft = Self.format(DialBezier(x1: x1, y1: y1, x2: x2, y2: y2))
    }

    private static func format(_ bezier: DialBezier) -> String {
        [bezier.x1, bezier.y1, bezier.x2, bezier.y2]
            .map { $0.formatted(step: 0.01) }
            .joined(separator: ", ")
    }
}

private struct SpringVisualization: View {
    let spring: DialSpring

    var body: some View {
        Canvas { context, size in
            let width = size.width
            let height = size.height
            let points = generateCurve(in: width, height: height)

            for index in 1..<4 {
                let horizontalY = (height / 4) * CGFloat(index)
                let verticalX = (width / 4) * CGFloat(index)

                var horizontal = Path()
                horizontal.move(to: CGPoint(x: 0, y: horizontalY))
                horizontal.addLine(to: CGPoint(x: width, y: horizontalY))
                context.stroke(horizontal, with: .color(Color.primary.opacity(0.08)), lineWidth: 1)

                var vertical = Path()
                vertical.move(to: CGPoint(x: verticalX, y: 0))
                vertical.addLine(to: CGPoint(x: verticalX, y: height))
                context.stroke(vertical, with: .color(Color.primary.opacity(0.08)), lineWidth: 1)
            }

            var midpoint = Path()
            midpoint.move(to: CGPoint(x: 0, y: height / 2))
            midpoint.addLine(to: CGPoint(x: width, y: height / 2))
            context.stroke(midpoint, with: .color(Color.primary.opacity(0.15)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

            var curve = Path()
            curve.addLines(points)
            context.stroke(curve, with: .color(Color.primary.opacity(0.62)), lineWidth: 2)
        }
        .background(DialRowBackground(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func generateCurve(in width: CGFloat, height: CGFloat) -> [CGPoint] {
        let physics = spring.resolvedPhysics
        let steps = 100
        let duration = 2.0
        let dt = duration / Double(steps)

        var position = 0.0
        var velocity = 0.0
        var rawValues: [(time: Double, value: Double)] = []

        for index in 0...steps {
            let time = Double(index) * dt
            rawValues.append((time: time, value: position))

            let target = 1.0
            let springForce = -physics.stiffness * (position - target)
            let dampingForce = -physics.damping * velocity
            let acceleration = (springForce + dampingForce) / physics.mass

            velocity += acceleration * dt
            position += velocity * dt
        }

        let values = rawValues.map(\.value)
        let minValue = values.min() ?? 0
        let maxValue = values.max() ?? 1
        let valueRange = max(maxValue - minValue, 0.001)

        return rawValues.map { point in
            let x = CGFloat(point.time / duration) * width
            let normalized = (point.value - minValue) / valueRange
            let y = height - CGFloat(normalized) * height * 0.6 - height * 0.2
            return CGPoint(x: x, y: y)
        }
    }
}

private struct EasingVisualization: View {
    let bezier: DialBezier
    let set: (DialBezier) -> Void

    var body: some View {
        Canvas { context, size in
            for index in 1..<4 {
                let horizontalY = (size.height / 4) * CGFloat(index)
                let verticalX = (size.width / 4) * CGFloat(index)

                var horizontal = Path()
                horizontal.move(to: CGPoint(x: 0, y: horizontalY))
                horizontal.addLine(to: CGPoint(x: size.width, y: horizontalY))
                context.stroke(horizontal, with: .color(Color.primary.opacity(0.08)), lineWidth: 1)

                var vertical = Path()
                vertical.move(to: CGPoint(x: verticalX, y: 0))
                vertical.addLine(to: CGPoint(x: verticalX, y: size.height))
                context.stroke(vertical, with: .color(Color.primary.opacity(0.08)), lineWidth: 1)
            }

            var axis = Path()
            axis.move(to: .init(x: 0, y: size.height))
            axis.addLine(to: .init(x: size.width, y: 0))
            context.stroke(axis, with: .color(Color.primary.opacity(0.15)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

            var curve = Path()
            let points = easingPoints(in: size)
            curve.addLines(points)
            context.stroke(curve, with: .color(Color.primary.opacity(0.62)), lineWidth: 2)
        }
        .overlay {
            GeometryReader { proxy in
                ForEach(0..<2, id: \.self) { i in
                    let w = proxy.size.width, h = proxy.size.height
                    let x = (i == 0 ? bezier.x1 : bezier.x2) * w
                    let y = min(h - 7, max(7, (1 - (i == 0 ? bezier.y1 : bezier.y2)) * h))
                    Path { p in
                        p.move(to: CGPoint(x: i == 0 ? 0 : w, y: i == 0 ? h : 0))
                        p.addLine(to: CGPoint(x: x, y: y))
                    }.stroke(.primary.opacity(0.45))
                    Circle().fill(.primary).frame(width: 12, height: 12).frame(width: 36, height: 36)
                        .contentShape(Rectangle()).position(x: min(w-6, max(6, x)), y: y)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("bezier")).onChanged { drag in
                            var b = bezier
                            let u = dialRound(drag.location.x / max(1,w), step: 0.01, within: 0...1)
                            let v = dialRound(1 - drag.location.y / max(1,h), step: 0.01, within: -1...2)
                            if i == 0 { b.x1 = u; b.y1 = v } else { b.x2 = u; b.y2 = v }
                            set(b)
                        })
                }
            }.coordinateSpace(name: "bezier")
        }
        .background(DialRowBackground(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func easingPoints(in size: CGSize) -> [CGPoint] {
        (0...80).map { index in
            let t = CGFloat(index) / 80
            let point = cubicPoint(for: t)
            return CGPoint(x: point.x * size.width, y: size.height - point.y * size.height)
        }
    }

    private func cubicPoint(for t: CGFloat) -> CGPoint {
        CGPoint(
            x: cubic(t, 0, CGFloat(bezier.x1), CGFloat(bezier.x2), 1),
            y: cubic(t, 0, CGFloat(bezier.y1), CGFloat(bezier.y2), 1)
        )
    }

    private func cubic(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
        let mt = 1 - t
        return mt * mt * mt * a
            + 3 * mt * mt * t * b
            + 3 * mt * t * t * c
            + t * t * t * d
    }
}

private func slider(
    range: ClosedRange<Double>,
    step: Double,
    unit: String? = nil,
    get: @escaping () -> Double,
    set: @escaping (Double) -> Void
) -> DialResolvedSlider {
    DialResolvedSlider(range: range, step: step, unit: unit, get: get, set: set)
}

@discardableResult func dialCopyTextToPasteboard(_ text: String) -> Bool {
    #if canImport(UIKit)
    UIPasteboard.general.string = text
    return true
    #elseif canImport(AppKit)
    NSPasteboard.general.clearContents()
    return NSPasteboard.general.setString(text, forType: .string)
    #endif
}

private extension Double {
    func formatted(step: Double) -> String {
        dialFormattedNumber(self, step: step)
    }
}

package func dialHexUsesExplicitAlpha(_ hex: String) -> Bool {
    let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
    return cleaned.count == 8 || cleaned.count == 4
}

package func dialColor(from hex: String) -> Color? {
    guard let color = DialRGBA(hex) else { return nil }
    return Color(color.p3 ? .displayP3 : .sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
}

package func dialHexString(from color: Color, prefersAlphaOutput: Bool = false) -> String? {
    #if canImport(UIKit)
    let uiColor = UIColor(color)
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 0

    guard uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
        return nil
    }

    let redValue = Int(round(min(1, max(0, red)) * 255))
    let greenValue = Int(round(min(1, max(0, green)) * 255))
    let blueValue = Int(round(min(1, max(0, blue)) * 255))
    let alphaValue = Int(round(min(1, max(0, alpha)) * 255))

    if prefersAlphaOutput || alphaValue < 255 {
        return String(format: "#%02X%02X%02X%02X", redValue, greenValue, blueValue, alphaValue)
    }

    return String(format: "#%02X%02X%02X", redValue, greenValue, blueValue)
    #elseif canImport(AppKit)
    guard let nsColor = NSColor(color).usingColorSpace(.sRGB) else {
        return nil
    }

    let redValue = Int(round(min(1, max(0, nsColor.redComponent)) * 255))
    let greenValue = Int(round(min(1, max(0, nsColor.greenComponent)) * 255))
    let blueValue = Int(round(min(1, max(0, nsColor.blueComponent)) * 255))
    let alphaValue = Int(round(min(1, max(0, nsColor.alphaComponent)) * 255))

    if prefersAlphaOutput || alphaValue < 255 {
        return String(format: "#%02X%02X%02X%02X", redValue, greenValue, blueValue, alphaValue)
    }

    return String(format: "#%02X%02X%02X", redValue, greenValue, blueValue)
    #else
    return nil
    #endif
}
