import SwiftUI
import DialKitCore
#if canImport(UIKit)
import UIKit
#endif

/// The toolbar's Copy button and, when `dialkit-save` is running on your Mac,
/// a Save changes button that writes the tuned values into your code.
struct DialCopyAndSaveButtons: View {
    @ObservedObject var panel: AnyDialPanelBox
    @ObservedObject var client: DialSaveClient

    @State private var copied = false
    @State private var status: Status = .idle
    @State private var showsPairing = false
    @State private var pairingDraft = ""
    @State private var showsSkipped = false

    enum Status: Equatable {
        case idle
        case saving
        case saved(written: Int, total: Int, skipped: [String])
        case failed(String)
    }

    var body: some View {
        Group {
            #if DEBUG
            if client.isAvailable {
                copyButton(iconOnly: true)
                saveButton
            } else {
                copyButton(iconOnly: false)
            }
            #else
            copyButton(iconOnly: false)
            #endif
        }
        .onAppear { client.start() }
        .alert("Pair with dialkit-save", isPresented: $showsPairing) {
            TextField("Code", text: $pairingDraft)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            Button("Pair") {
                client.pairingCode = pairingDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                save()
            }
            Button("Cancel", role: .cancel) { status = .idle }
        } message: {
            Text("Enter the pairing code that dialkit-save printed in Terminal on your Mac. You only need to do this once.")
        }
        .alert(skippedTitle, isPresented: $showsSkipped) {
            Button("Copy prompt") { dialCopyTextToPasteboard(panel.copyInstructionText) }
            Button("OK", role: .cancel) {}
        } message: {
            Text(skippedMessage)
        }
    }

    private func copyButton(iconOnly: Bool) -> some View {
        Button {
            dialCopyTextToPasteboard(panel.copyInstructionText)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                copied = false
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 13, weight: .semibold))
                if !iconOnly {
                    Text("Copy")
                        .font(.system(size: 13, weight: .medium))
                }
            }
            .foregroundStyle(DialTheme.textLabel)
            .frame(width: iconOnly ? 44 : nil, height: 44)
            .padding(.horizontal, iconOnly ? 0 : 12)
            .background(DialRowBackground(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Copy prompt")
    }

    private var hasChanges: Bool { !panel.sourceEdits.isEmpty }

    private var saveButton: some View {
        Button {
            save()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: saveIcon)
                    .font(.system(size: 13, weight: .semibold))
                Text(saveLabel)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(DialTheme.textLabel)
            .frame(height: 44)
            .padding(.horizontal, 12)
            .background(DialRowBackground(cornerRadius: 8))
            .opacity(isDimmed ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .disabled(status == .saving)
        .accessibilityLabel("Save changes")
        .accessibilityHint(hasChanges ? "Writes the changed values into your code" : "No changes to save")
        .onChange(of: panel.sourceEdits.map(\.key)) { _, _ in
            if case .saved = status { status = .idle }
            if case .failed = status { status = .idle }
        }
    }

    private var isDimmed: Bool {
        switch status {
        case .idle: return !hasChanges
        case .saving: return true
        case .saved, .failed: return false
        }
    }

    private var saveIcon: String {
        switch status {
        case .idle, .saving: return "square.and.arrow.down"
        case let .saved(written, total, _): return written == total ? "checkmark" : "exclamationmark.circle"
        case .failed: return "exclamationmark.triangle"
        }
    }

    private var saveLabel: String {
        switch status {
        case .idle: return "Save"
        case .saving: return "Saving"
        case let .saved(written, total, _): return written == total ? "Saved" : "Saved \(written) of \(total)"
        case .failed: return "Retry"
        }
    }

    private var skippedTitle: String {
        if case .failed = status { return "Couldn't Save" }
        return "Some values weren't saved"
    }

    private var skippedMessage: String {
        switch status {
        case let .saved(_, _, skipped):
            return skipped.joined(separator: "\n") + "\n\nCopy prompt still has every value for your AI agent."
        case let .failed(message):
            return message
        default:
            return ""
        }
    }

    private func save() {
        guard status != .saving else { return }
        if case let .saved(written, total, _) = status, written < total, !hasChanges {
            showsSkipped = true
            return
        }
        let edits = panel.sourceEdits
        guard !edits.isEmpty, let site = panel.sourceSite else { return }
        status = .saving
        let request = DialSourceRequest(op: "apply", file: site.file, line: site.line,
                                        type: panel.modelTypeName, panel: panel.name, edits: edits)
        Task { @MainActor in
            do {
                let reply = try await client.send(request)
                switch reply.error {
                case "pair"?:
                    pairingDraft = ""
                    status = .idle
                    showsPairing = true
                    return
                case "locked"?:
                    status = .failed("dialkit-save stopped accepting pairing codes after too many wrong tries. Restart it on your Mac and try again.")
                    showsSkipped = true
                    return
                case let message?:
                    status = .failed(message)
                    showsSkipped = true
                    return
                case nil:
                    break
                }
                let results = reply.results ?? []
                let savedKeys = Set(edits.map(\.key)).filter { key in
                    let forKey = results.filter { $0.key == key }
                    return !forKey.isEmpty && forKey.allSatisfy(\.saved)
                }
                panel.markSourceSaved(keys: savedKeys)
                let written = results.filter(\.saved).count
                let skipped = results.filter { !$0.saved }.map { "\($0.path): \($0.reason ?? "not written")" }
                status = .saved(written: written, total: results.count, skipped: skipped)
                if !skipped.isEmpty { showsSkipped = true }
                #if os(iOS)
                UINotificationFeedbackGenerator().notificationOccurred(skipped.isEmpty ? .success : .warning)
                #endif
            } catch {
                status = .failed(error.localizedDescription)
                showsSkipped = true
            }
        }
    }
}
