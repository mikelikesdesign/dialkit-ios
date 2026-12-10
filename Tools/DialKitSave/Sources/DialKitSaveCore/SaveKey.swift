import Foundation
import Security

/// The shared secret that lets only apps you built save to your code.
///
/// `dialkit-save` keeps a random key in `<root>/.dialkit/save-key`, readable only by you.
/// A Debug-only build phase copies that file into your app, and the app sends it with every
/// request. Phones on the network must send the matching key. The Simulator and Mac apps
/// connect over this Mac's loopback and don't need it.
public enum SaveKey {
    public static let folderName = ".dialkit"
    public static let fileName = "save-key"

    public static func url(root: URL) -> URL {
        root.appendingPathComponent(folderName, isDirectory: true).appendingPathComponent(fileName)
    }

    /// Reads the key under `root`, creating it the first time. Keeps the file out of git:
    /// adds `.dialkit/` to `root/.gitignore` if there is one, otherwise puts a `.gitignore`
    /// that ignores everything inside `.dialkit/`.
    public static func loadOrCreate(root: URL) throws -> String {
        let fileManager = FileManager.default
        let folder = root.appendingPathComponent(folderName, isDirectory: true)
        let file = url(root: root)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        try keepOutOfGit(root: root, folder: folder)

        if let existing = try? String(contentsOf: file, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), isWellFormed(existing) {
            // Tighten permissions in case the file was copied around.
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return existing
        }

        let key = try generate()
        // Create it readable only by you before any key is written into it.
        fileManager.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
        try Data((key + "\n").utf8).write(to: file)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return key
    }

    /// 32 random bytes as 64 lowercase hex characters.
    public static func generate() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "couldn't create a random save key"])
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func isWellFormed(_ key: String) -> Bool {
        key.utf8.count == 64 && key.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func keepOutOfGit(root: URL, folder: URL) throws {
        let rootIgnore = root.appendingPathComponent(".gitignore")
        if let text = try? String(contentsOf: rootIgnore, encoding: .utf8) {
            let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            let entries: Set<String> = [".dialkit", ".dialkit/", "/.dialkit", "/.dialkit/"]
            if lines.contains(where: entries.contains) { return }
            let prefix = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
            try (text + prefix + ".dialkit/\n").write(to: rootIgnore, atomically: true, encoding: .utf8)
        } else {
            let folderIgnore = folder.appendingPathComponent(".gitignore")
            if !FileManager.default.fileExists(atPath: folderIgnore.path) {
                try "*\n".write(to: folderIgnore, atomically: true, encoding: .utf8)
            }
        }
    }

    /// Whether a request may be answered. Loopback connections (the Simulator, Mac apps)
    /// need no key; anything else must send the key, compared in constant time.
    public static func allows(_ sent: String?, expected: String, fromLoopback: Bool) -> Bool {
        if fromLoopback { return true }
        guard let sent else { return false }
        return constantTimeEqual(sent, expected)
    }

    /// Compares every byte whatever the first difference, so timing reveals nothing about the key.
    public static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        var difference = UInt8(x.count == y.count ? 0 : 1)
        for index in 0..<max(x.count, y.count) {
            let left = index < x.count ? x[index] : 0
            let right = index < y.count ? y[index] : 0
            difference |= left ^ right
        }
        return difference == 0
    }
}
