import SwiftUI
@_exported import DialKitCore

public enum DialPosition: String, CaseIterable {
    case topRight
    case topLeft
    case bottomRight
    case bottomLeft
}

public enum DialMode: String, CaseIterable {
    case drawer
    case inline
}

public enum DialAppearance {
    case dark, light, system
    func scheme(_ system: ColorScheme) -> ColorScheme {
        switch self { case .dark: return .dark; case .light: return .light; case .system: return system }
    }
}

// Resolve the scheme on the presenting panel. The sheet's native controls and
// background need a presentation preference as well as the SwiftUI environment.
private struct DialSheet<Sheet: View>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Binding var isPresented: Bool
    let sheet: () -> Sheet

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            sheet().preferredColorScheme(scheme)
        }
    }
}

extension View {
    func dialSheet<Sheet: View>(
        isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Sheet
    ) -> some View {
        modifier(DialSheet(isPresented: isPresented, sheet: content))
    }
}

public struct DialRoot: View {
    @ObservedObject private var store: DialStore
    private let theme: DialAppearance
    private let productionEnabled: Bool
    private let position: DialPosition
    private let defaultOpen: Bool
    private let mode: DialMode
    private let storageID: String
    private let showsFAB: Bool
    private let isPresented: Binding<Bool>?

    public init(
        position: DialPosition = .bottomRight,
        defaultOpen: Bool = false,
        mode: DialMode = .drawer,
        storageID: String = "default",
        theme: DialAppearance = .dark,
        productionEnabled: Bool = false
    ) {
        self.theme = theme
        self.productionEnabled = productionEnabled
        self.position = position
        self.defaultOpen = defaultOpen
        self.mode = mode
        self.storageID = storageID
        self.showsFAB = mode == .drawer
        self.isPresented = nil
        self._store = ObservedObject(wrappedValue: DialStore.shared)
    }

    public init(
        position: DialPosition = .bottomRight,
        storageID: String = "default",
        showsFAB: Bool = false,
        isPresented: Binding<Bool>,
        theme: DialAppearance = .dark,
        productionEnabled: Bool = false
    ) {
        self.theme = theme
        self.productionEnabled = productionEnabled
        self.position = position
        self.defaultOpen = isPresented.wrappedValue
        self.mode = .drawer
        self.storageID = storageID
        self.showsFAB = showsFAB
        self.isPresented = isPresented
        self._store = ObservedObject(wrappedValue: DialStore.shared)
    }

    public var body: some View {
        Group {
            if (!productionEnabled && !_isDebugAssertConfiguration()) || store.panels.isEmpty {
                EmptyView()
            } else if mode == .inline {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(store.panels) { panel in
                        DialPanelContainer(panel: panel, defaultOpen: true, inline: true)
                    }
                }
                .dialVersionCaptureBoundary()
            } else {
                DialDrawerHost(
                    store: store,
                    position: position,
                    defaultOpen: defaultOpen,
                    storageID: storageID,
                    showsFAB: showsFAB,
                    isPresented: isPresented
                )
            }
        }
        .transformEnvironment(\.colorScheme) { $0 = theme.scheme($0) }
        .onAppear {
            // Look for dialkit-save before the drawer first opens, so Save is already
            // in place instead of appearing a moment later.
            DialSaveClient.shared.start()
        }
    }
}
