import DialKitCore
import SwiftUI

private enum DialShortcutKey: EnvironmentKey {
    static let defaultValue: [String: KeyboardShortcut] = [:]
}

extension EnvironmentValues {
    var dialShortcuts: [String: KeyboardShortcut] {
        get { self[DialShortcutKey.self] }
        set { self[DialShortcutKey.self] = newValue }
    }
}

public extension View {
    /// Assign hardware keyboard shortcuts by resolved path. Shift reverses a slider shortcut.
    func dialShortcuts(_ shortcuts: [String: KeyboardShortcut]) -> some View {
        environment(\.dialShortcuts, shortcuts)
    }
}

struct DialShortcutModifier: ViewModifier {
    let control: DialResolvedControl
    let shortcut: KeyboardShortcut?
    let enabled: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if let shortcut {
            switch control.kind {
            case .slider(let slider):
                content.background {
                    shortcutButton(shortcut) { slider.set(min(slider.range.upperBound, slider.get() + slider.step)) }
                    if !shortcut.modifiers.contains(.shift) {
                        shortcutButton(.init(shortcut.key, modifiers: shortcut.modifiers.union(.shift))) {
                            slider.set(max(slider.range.lowerBound, slider.get() - slider.step))
                        }
                    }
                }
            case .toggle(let toggle):
                content.background {
                    shortcutButton(shortcut) { toggle.set(!toggle.get()) }
                }
            default: content
            }
        } else { content }
    }

    @ViewBuilder private func shortcutButton(_ shortcut: KeyboardShortcut, action: @escaping () -> Void) -> some View {
        if enabled {
            Button(control.label, action: action)
                .keyboardShortcut(shortcut)
                .frame(width: 0, height: 0)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
