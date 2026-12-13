import FavIcon
import passKit
import UIKit

enum FaviconURL {
    /// Same rules the detail screen has always used: prefer https, and add a scheme when missing.
    static func normalized(_ urlString: String) -> String {
        let lowercased = urlString.lowercased()
        if lowercased.hasPrefix("http://") {
            return urlString.replacingOccurrences(of: "http://", with: "https://", options: .caseInsensitive, range: urlString.range(of: "http://"))
        }
        if lowercased.hasPrefix("https://") {
            return urlString
        }
        return "https://\(urlString)"
    }

    /// Host of a URL as shown in lists: no scheme, `www.`, port, path or query.
    static func displayHost(_ urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let host = URLComponents(string: normalized(trimmed))?.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        return host.hasPrefix("www.") && host.count > 4 ? String(host.dropFirst(4)) : host
    }

    /// A string is only trusted as a host when it cannot be anything else: dot separated labels of letters, digits and hyphens
    /// and an alphabetic top-level domain. Usernames and emails (`@`), spaces, paths and IP addresses are rejected.
    static func hostname(_ candidate: String) -> String? {
        let labels = candidate.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let tld = labels.last, tld.count >= 2, tld.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return nil
        }
        let valid = labels.allSatisfy { label in
            !label.isEmpty && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
        return valid ? candidate : nil
    }

    static func domainGuess(fromName name: String) -> String? {
        hostname(name)
    }

    /// The outermost folder that looks like a host, e.g. `shop.example.com` for `shop.example.com/user@example.com`.
    /// Folders are the site, so nested helper folders (`Work > production`) never override a hostname above them.
    static func domainGuess(fromFolders folders: [String]) -> String? {
        folders.lazy.compactMap { hostname($0) }.first
    }

    /// Best host that needs no decryption. Folders come first because entries are often named after the account
    /// (`user@example.com`) inside a folder named after the site. A `url:` field would beat both, but reading it
    /// needs a decryption per entry, so it is only used for entries where nothing here matches.
    static func cheapGuess(name: String, folders: [String]) -> String? {
        domainGuess(fromFolders: folders) ?? domainGuess(fromName: name)
    }
}

enum FaviconOutcome: Sendable {
    case fetched
    case failed
    case skipped
}

struct FaviconProgress: Equatable, Sendable {
    var total = 0
    var fetched = 0
    var failed = 0
    var skipped = 0

    var processed: Int {
        fetched + failed + skipped
    }

    var fraction: Double {
        total == 0 ? 0 : min(1, Double(processed) / Double(total))
    }

    mutating func record(_ outcome: FaviconOutcome) {
        switch outcome {
        case .fetched: fetched += 1
        case .failed: failed += 1
        case .skipped: skipped += 1
        }
    }
}

enum BoundedRunner {
    /// Pulls inputs one by one, runs at most `limit` jobs at a time and waits `spacing` between starts.
    @MainActor
    static func process<Input: Sendable, Output: Sendable>(
        limit: Int,
        spacing: Duration,
        next: () async -> Input?,
        work: @escaping @Sendable (Input) async -> Output,
        handle: (Output) -> Void
    ) async {
        await withTaskGroup(of: Output.self) { group in
            var inFlight = 0
            while !Task.isCancelled, let input = await next() {
                if inFlight >= max(1, limit), let output = await group.next() {
                    inFlight -= 1
                    handle(output)
                }
                group.addTask { await work(input) }
                inFlight += 1
                if spacing > .zero {
                    try? await Task.sleep(for: spacing)
                }
            }
            for await output in group {
                handle(output)
            }
        }
    }
}

enum FaviconDownloader {
    /// JPEG data of the preferred icon, or nil when the site has none or is unreachable.
    static func download(urlString: String) async -> Data? {
        await withCheckedContinuation { continuation in
            do {
                try FavIcon.downloadPreferred(FaviconURL.normalized(urlString)) { result in
                    if case let .success(image) = result {
                        continuation.resume(returning: image.jpegData(compressionQuality: 1))
                    } else {
                        continuation.resume(returning: nil)
                    }
                }
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }
}

/// Fetches icons for every entry that has none yet (or all, when replacing). Entries in a folder or with a name that is a
/// hostname need no decryption; the others are decrypted (prompting for passphrase or PIN) to read their `url:` field.
@Observable @MainActor
final class FaviconFetcher {
    enum State: Equatable {
        case idle
        case running(FaviconProgress)
        case finished(FaviconProgress, Ending)
    }

    enum Ending: Equatable {
        case completed
        case cancelled
        case stopped
    }

    typealias Decryptor = @MainActor (String) async throws -> Password

    static let shared = FaviconFetcher()

    static let concurrency = 4
    static let spacing: Duration = .milliseconds(150)

    private(set) var state: State = .idle
    /// Bumps whenever new icons were stored so visible views can reload them.
    private(set) var revision = 0

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let store: PasswordStore
    @ObservationIgnored private let metadata: PasswordMetadataCache

    init(store: PasswordStore = .shared, metadata: PasswordMetadataCache = .shared) {
        self.store = store
        self.metadata = metadata
    }

    var isRunning: Bool {
        if case .running = state { true } else { false }
    }

    func start(replaceExisting: Bool = false, decrypt: @escaping Decryptor) {
        guard !isRunning else {
            return
        }
        let entities = store.fetchPasswordEntityCoreData(withDir: false).filter { !$0.isDir }
        var progress = FaviconProgress(total: entities.count)
        var named: [(path: String, url: String)] = []
        var needsDecrypt: [String] = []
        for entity in entities {
            if entity.image != nil, !replaceExisting {
                progress.record(.skipped)
            } else if let host = FaviconURL.cheapGuess(name: entity.name, folders: entity.getDirArray()) {
                named.append((entity.path, host))
            } else {
                needsDecrypt.append(entity.path)
            }
        }
        state = .running(progress)
        task = Task { [weak self] in
            await self?.run(named: named, needsDecrypt: needsDecrypt, progress: progress, decrypt: decrypt)
        }
    }

    func cancel() {
        task?.cancel()
    }

    /// Drops every stored icon so the next fetch starts from scratch.
    func removeAllIcons() {
        for entity in store.fetchPasswordEntityCoreData(withDir: false) where entity.image != nil {
            entity.image = nil
        }
        PersistenceController.shared.save()
        revision += 1
    }

    func reset() {
        if !isRunning {
            state = .idle
        }
    }

    private struct Job: Sendable {
        let path: String
        let url: String
    }

    private func run(named: [(path: String, url: String)], needsDecrypt: [String], progress initial: FaviconProgress, decrypt: Decryptor) async {
        var progress = initial
        var namedQueue = named[...]
        var decryptQueue = needsDecrypt[...]
        var stopped = false
        var unsaved = 0

        await BoundedRunner.process(
            limit: Self.concurrency,
            spacing: Self.spacing,
            next: { () async -> Job? in
                if let item = namedQueue.popFirst() {
                    return Job(path: item.path, url: item.url)
                }
                while !stopped, !Task.isCancelled, let path = decryptQueue.popFirst() {
                    do {
                        let password = try await decrypt(path)
                        metadata.record(path: path, password: password, save: false)
                        if let url = password.urlString, !url.isEmpty {
                            return Job(path: path, url: url)
                        }
                        progress.record(.skipped)
                    } catch {
                        if Self.shouldStop(after: error) {
                            stopped = true
                        } else {
                            progress.record(.failed)
                        }
                    }
                    state = .running(progress)
                }
                return nil
            },
            work: { job in
                (job.path, await FaviconDownloader.download(urlString: job.url))
            },
            handle: { path, data in
                if let data, let entity = store.fetchPasswordEntity(with: path) {
                    entity.image = data
                    progress.record(.fetched)
                    unsaved += 1
                } else {
                    progress.record(.failed)
                }
                if unsaved >= 10 {
                    metadata.save()
                    PersistenceController.shared.save()
                    unsaved = 0
                    revision += 1
                }
                state = .running(progress)
            }
        )

        metadata.save()
        PersistenceController.shared.save()
        revision += 1
        // Entries never reached because of a stop or cancel are not counted as anything.
        let ending: Ending = stopped ? .stopped : (Task.isCancelled ? .cancelled : .completed)
        state = .finished(progress, ending)
        task = nil
    }

    private static func shouldStop(after error: Error) -> Bool {
        if let error = error as? ModelError {
            switch error {
            case .cancelled, .missingKey: return true
            case .passwordDoesNotExist: return false
            }
        }
        if let error = error as? AppError, case .wrongPassphrase = error {
            return true
        }
        return false
    }
}
