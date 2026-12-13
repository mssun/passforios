import passKit
import SwiftUI

struct PasswordMetadata: Codable, Equatable, Sendable {
    var username: String?
    var url: String?
}

extension RowSubtitle {
    /// Text shown under an entry name. Entries are usually named after the account, so without cached metadata
    /// the username falls back to the name and the URL to the site folder.
    func text(name: String, folders: [String], metadata: PasswordMetadata?) -> String {
        switch self {
        case .folder:
            return folders.joined(separator: " > ")
        case .username:
            return metadata?.username ?? name
        case .url:
            if let url = metadata?.url {
                return Self.displayURL(url)
            }
            return FaviconURL.domainGuess(fromFolders: folders) ?? ""
        }
    }

    static func displayURL(_ url: String?) -> String {
        guard var url, !url.isEmpty else {
            return ""
        }
        for prefix in ["https://", "http://"] where url.lowercased().hasPrefix(prefix) {
            url.removeFirst(prefix.count)
        }
        return url.hasSuffix("/") ? String(url.dropLast()) : url
    }
}

/// Usernames and URLs only exist inside the encrypted files. To show them in lists they are kept in a small file
/// inside the app sandbox (device-lock protected, not backed up), filled whenever an entry is decrypted.
@Observable @MainActor
final class PasswordMetadataCache {
    static let shared = PasswordMetadataCache()

    private(set) var entries: [String: PasswordMetadata]

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let isEnabled: () -> Bool

    init(fileURL: URL? = PasswordMetadataCache.defaultFileURL, isEnabled: @escaping () -> Bool = { Defaults.rowSubtitle != .folder }) {
        self.fileURL = fileURL
        self.isEnabled = isEnabled
        entries = fileURL.flatMap { try? Data(contentsOf: $0) }.flatMap { Self.decode($0) } ?? [:]
    }

    nonisolated static var defaultFileURL: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("passforios", isDirectory: true)
            .appendingPathComponent("metadata.json")
    }

    nonisolated static func encode(_ entries: [String: PasswordMetadata]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(entries)
    }

    nonisolated static func decode(_ data: Data) -> [String: PasswordMetadata]? {
        try? JSONDecoder().decode([String: PasswordMetadata].self, from: data)
    }

    var isEmpty: Bool {
        entries.isEmpty
    }

    func metadata(for path: String) -> PasswordMetadata? {
        entries[path]
    }

    func record(path: String, password: Password, save shouldSave: Bool = true) {
        let username = [password.username, password.user, password.login].lazy.compactMap { $0 }.first { !$0.isEmpty }
        record(path: path, metadata: PasswordMetadata(username: username, url: password.urlString?.nilIfEmpty), save: shouldSave)
    }

    func record(path: String, metadata: PasswordMetadata, save shouldSave: Bool = true) {
        guard isEnabled(), entries[path] != metadata else {
            return
        }
        entries[path] = metadata
        if shouldSave {
            save()
        }
    }

    func remove(path: String) {
        if entries.removeValue(forKey: path) != nil {
            save()
        }
    }

    /// Drops entries whose file no longer exists, which covers deletes and renames.
    func prune(keeping paths: Set<String>) {
        let stale = entries.keys.filter { !paths.contains($0) }
        guard !stale.isEmpty else {
            return
        }
        stale.forEach { entries.removeValue(forKey: $0) }
        save()
    }

    func removeAll() {
        entries = [:]
        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    func save() {
        guard let fileURL, let data = Self.encode(entries) else {
            return
        }
        do {
            var directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var excluded = URLResourceValues()
            excluded.isExcludedFromBackup = true
            try? directory.setResourceValues(excluded)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        } catch {
            return
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
