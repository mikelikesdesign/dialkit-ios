import SwiftUI
import DialKitCore
#if canImport(UIKit)
import UIKit
#endif

/// The panel toolbar's Save changes and Copy prompt buttons, matching DialKit web:
/// - With `dialkit-save` running: a wide, filled **Save changes** and a square,
///   icon-only, quiet **Copy prompt**.
/// - Without it: **Copy prompt** fills the row on its own.
/// Wording and timing follow web's source-apply.ts.
struct DialCopyAndSaveButtons: View {
    @ObservedObject var panel: AnyDialPanelBox
    @ObservedObject var client: DialSaveClient

    @State private var save: SaveFace = .idle
    @State private var copy: CopyFace = .idle
    @State private var resetTask: Task<Void, Never>?
    @State private var copyResetTask: Task<Void, Never>?

    // Web's timings (source-apply.ts).
    static let saveMinimum: Duration = .milliseconds(1650)
    static let feedbackShort: Duration = .milliseconds(1500)
    static let feedbackLong: Duration = .milliseconds(2500)
    static let copyOffer: Duration = .milliseconds(10000)

    enum SaveFace: Equatable {
        case idle
        case saving
        case saved(detail: String)
        case partial(written: Int, attempted: Int, detail: String)
        case failed(detail: String)
    }

    enum CopyFace: Equatable {
        case idle
        case copied(label: String)
        /// After a save that couldn't write everything: Copy takes the filled style and its
        /// next tap copies only these keys (nil: the full prompt).
        case offer(keys: Set<String>?, count: Int)
    }

    private var showsSave: Bool {
        #if DEBUG
        return client.isAvailable
        #else
        return false
        #endif
    }

    var body: some View {
        HStack(spacing: 6) {
            if showsSave {
                saveButton
                copyButton(wide: false)
            } else {
                copyButton(wide: true)
            }
        }
        // Save showing up once the helper answers must not ride along with the drawer's
        // open animation and slide in. Only that switch is unanimated; the row still moves
        // with the drawer. DialRoot starts looking for the helper before the drawer opens.
        .animation(nil, value: showsSave)
        .onAppear { client.start() }
        .onDisappear {
            resetTask?.cancel()
            copyResetTask?.cancel()
        }
    }

    // MARK: - Save changes

    // Read on every render, so every slider tick: keep it to an Equatable check.
    private var hasChanges: Bool { panel.hasSourceChanges }

    private var saveDisabled: Bool { save == .idle && !hasChanges }

    private var saveButton: some View {
        Button {
            performSave()
        } label: {
            HStack(spacing: 8) {
                saveIcon
                    .frame(width: 16, height: 16)
                Text(saveLabel)
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .contentTransition(.interpolate)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .foregroundStyle(DialTheme.panelBackground)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(DialTheme.textRoot)
            )
            .opacity(saveDisabled ? 0.35 : 1)
            .animation(.easeOut(duration: 0.18), value: save)
        }
        .buttonStyle(DialActionPressStyle(scale: 0.98))
        .accessibilityLabel("Save changes")
        .accessibilityValue(saveLabel == "Save changes" ? "" : saveLabel)
        .accessibilityHint(saveHint)
        .help(saveHint)
        .onChange(of: panel.hasSourceChanges) { _, changed in
            // A new edit ends any result on show. A save itself clears the changes;
            // that must not end the Saved face it just put up.
            if !changed { return }
            if case .saving = save { return }
            if save != .idle {
                resetTask?.cancel()
                save = .idle
            }
        }
    }

    @ViewBuilder
    private var saveIcon: some View {
        switch save {
        case .idle, .saving:
            DialSaveIcon()
        case .saved, .partial:
            Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
        case .failed:
            Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
        }
    }

    private var saveLabel: String {
        switch save {
        case .idle: return "Save changes"
        case .saving: return "Saving…"
        case .saved: return "Saved"
        case let .partial(written, attempted, _): return "Saved \(written) of \(attempted)"
        case .failed: return "Couldn't save"
        }
    }

    private var saveHint: String {
        switch save {
        case .idle: return hasChanges ? "Save changes" : "No changes to save"
        case .saving: return "Saving…"
        case let .saved(detail), let .partial(_, _, detail), let .failed(detail): return detail
        }
    }

    private func performSave() {
        guard save != .saving else { return }
        let edits = panel.sourceEdits
        guard !edits.isEmpty, let site = panel.sourceSite else { return }
        resetTask?.cancel()
        save = .saving
        let request = DialSourceRequest(op: "apply", file: site.file, line: site.line,
                                        type: panel.modelTypeName, panel: panel.name, edits: edits)
        let started = ContinuousClock.now
        Task { @MainActor in
            let outcome: Result<DialSourceReply, Error>
            do {
                outcome = .success(try await client.send(request))
            } catch {
                outcome = .failure(error)
            }
            // "Saving…" shows for at least as long as on web, however quick the write was.
            let elapsed = ContinuousClock.now - started
            if elapsed < Self.saveMinimum { try? await Task.sleep(for: Self.saveMinimum - elapsed) }
            finishSave(outcome, edits: edits)
        }
    }

    private func finishSave(_ outcome: Result<DialSourceReply, Error>, edits: [DialSourceEdit]) {
        let reply: DialSourceReply
        switch outcome {
        case let .failure(error):
            showSave(.failed(detail: "Nothing could be saved: \(error.localizedDescription)"), for: Self.feedbackLong)
            offerCopy(keys: nil, count: edits.count)
            haptic(.error)
            return
        case let .success(value):
            reply = value
        }
        if let message = reply.error {
            showSave(.failed(detail: "Nothing could be saved: \(message)"), for: Self.feedbackLong)
            offerCopy(keys: nil, count: edits.count)
            haptic(.error)
            return
        }

        let results = reply.results ?? []
        let savedKeys = Set(edits.map(\.key)).filter { key in
            let forKey = results.filter { $0.key == key }
            return !forKey.isEmpty && forKey.allSatisfy(\.saved)
        }
        panel.markSourceSaved(edits.filter { savedKeys.contains($0.key) })

        let written = results.filter(\.saved).count
        let skipped = results.filter { !$0.saved }
        let into = reply.files?.first.map { " to \($0)" } ?? ""
        let reasons = skipped.map { "\($0.path): \($0.reason ?? "not written")" }.joined(separator: "\n")

        if skipped.isEmpty {
            showSave(.saved(detail: "Saved \(Self.countValues(written))\(into)"), for: Self.feedbackShort)
            haptic(.success)
        } else if written == 0 {
            showSave(.failed(detail: "Nothing could be saved:\n\(reasons)"), for: Self.feedbackLong)
            offerCopy(keys: nil, count: skipped.count)
            haptic(.error)
        } else {
            let attempted = written + skipped.count
            showSave(.partial(written: written, attempted: attempted,
                              detail: "Saved \(written) of \(Self.countValues(attempted))\(into). Not saved:\n\(reasons)"),
                     for: Self.feedbackLong)
            offerCopy(keys: Set(skipped.map(\.key)), count: skipped.count)
            haptic(.warning)
        }
    }

    private func showSave(_ face: SaveFace, for duration: Duration) {
        save = face
        resetTask?.cancel()
        resetTask = Task { @MainActor in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            save = .idle
        }
    }

    // MARK: - Copy prompt

    private func copyButton(wide: Bool) -> some View {
        let primary: Bool
        if wide {
            primary = true
        } else if case .offer = copy {
            primary = true
        } else {
            primary = false
        }
        return Button {
            performCopy()
        } label: {
            HStack(spacing: wide ? 8 : 6) {
                Group {
                    if case .copied = copy {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                    } else {
                        Image(systemName: "clipboard").font(.system(size: 14, weight: .medium))
                    }
                }
                .frame(width: 16, height: 16)
                if wide {
                    Text(copyLabel)
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, wide ? 8 : 0)
            .frame(maxWidth: wide ? .infinity : nil)
            .frame(width: wide ? nil : 44, height: 44)
            .foregroundStyle(primary ? DialTheme.panelBackground : DialTheme.textRoot)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(primary ? DialTheme.textRoot : DialTheme.surfaceActive)
            )
            .animation(.easeOut(duration: 0.18), value: copy)
        }
        .buttonStyle(DialActionPressStyle(scale: wide ? 0.98 : 0.9))
        .accessibilityLabel(copyAccessibilityLabel)
        .help(copyAccessibilityLabel)
    }

    private var copyLabel: String {
        switch copy {
        case .idle: return "Copy prompt"
        case let .copied(label): return label
        case let .offer(keys, count): return keys == nil ? "Copy prompt" : "Copy \(count)"
        }
    }

    private var copyAccessibilityLabel: String {
        switch copy {
        case .idle: return "Copy prompt"
        case let .copied(label): return label
        case let .offer(keys, count):
            return keys == nil ? "Nothing could be saved. Copy the prompt"
                : "Copy the \(Self.countValues(count)) that couldn't be saved"
        }
    }

    private func performCopy() {
        switch copy {
        case let .offer(keys?, count):
            dialCopyTextToPasteboard(panel.copyInstructionText(keys: keys))
            showCopy(.copied(label: "Copied \(count)"), for: Self.feedbackShort)
        default:
            dialCopyTextToPasteboard(panel.copyInstructionText)
            showCopy(.copied(label: "Copied"), for: Self.feedbackShort)
        }
    }

    private func offerCopy(keys: Set<String>?, count: Int) {
        showCopy(.offer(keys: keys, count: count), for: Self.copyOffer)
    }

    private func showCopy(_ face: CopyFace, for duration: Duration) {
        copy = face
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            copy = .idle
        }
    }

    // MARK: - Helpers

    private static func countValues(_ count: Int) -> String {
        "\(count) value\(count == 1 ? "" : "s")"
    }

    private enum Haptic { case success, warning, error }

    private func haptic(_ kind: Haptic) {
        #if os(iOS)
        let generator = UINotificationFeedbackGenerator()
        switch kind {
        case .success: generator.notificationOccurred(.success)
        case .warning: generator.notificationOccurred(.warning)
        case .error: generator.notificationOccurred(.error)
        }
        #endif
    }
}

/// Web's press feedback: wide buttons shrink to 0.98, square ones to 0.9.
private struct DialActionPressStyle: ButtonStyle {
    let scale: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(response: 0.15, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Web's Save changes icon: a page with a folded corner and a down arrow
/// (icons.ts ICON_APPLY_SOURCE), on the library's 24-point grid. It stays still
/// while saving; the label says "Saving…".
private struct DialSaveIcon: View {
    var body: some View {
        ZStack {
            DialSavePage()
                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            DialSaveArrow()
                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

private struct DialSavePage: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        // Page: M19 9 V18 a3 3 0 0 1 -3 3 H8 a3 3 0 0 1 -3 -3 V6 a3 3 0 0 1 3 -3 H13 L19 9 Z
        path.move(to: p(19, 9))
        path.addLine(to: p(19, 18))
        path.addArc(tangent1End: p(19, 21), tangent2End: p(16, 21), radius: 3 * s)
        path.addLine(to: p(8, 21))
        path.addArc(tangent1End: p(5, 21), tangent2End: p(5, 18), radius: 3 * s)
        path.addLine(to: p(5, 6))
        path.addArc(tangent1End: p(5, 3), tangent2End: p(8, 3), radius: 3 * s)
        path.addLine(to: p(13, 3))
        path.closeSubpath()
        // Fold: M13 3 V7 a2 2 0 0 0 2 2 H19
        path.move(to: p(13, 3))
        path.addLine(to: p(13, 7))
        path.addArc(tangent1End: p(13, 9), tangent2End: p(15, 9), radius: 2 * s)
        path.addLine(to: p(19, 9))
        return path
    }
}

private struct DialSaveArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(12, 11.5))
        path.addLine(to: p(12, 17))
        path.move(to: p(9.5, 14.5))
        path.addLine(to: p(12, 17))
        path.addLine(to: p(14.5, 14.5))
        return path
    }
}
