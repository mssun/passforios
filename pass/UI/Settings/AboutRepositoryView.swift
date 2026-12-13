import passKit
import SwiftUI

@MainActor
struct AboutRepositoryView: View {
    private struct Statistics {
        let passwords: String
        let size: String
        let localCommits: String
        let lastSynced: String
        let commits: String
    }

    @State private var statistics: Statistics?

    var body: some View {
        List {
            if let statistics {
                Section {
                    LabeledContent("Passwords".localize(), value: statistics.passwords)
                    LabeledContent("Size".localize(), value: statistics.size)
                    LabeledContent("LocalCommits".localize(), value: statistics.localCommits)
                    LabeledContent("LastSynced".localize(), value: statistics.lastSynced)
                    LabeledContent("Commits".localize(), value: statistics.commits)
                    NavigationLink("CommitLogs".localize(), value: SettingsRoute.commitLogs)
                    NavigationLink("GitDiagnostics".localize(), value: SettingsRoute.gitDiagnostics)
                }
            }
        }
        .overlay {
            if statistics == nil {
                ProgressView()
            }
        }
        .navigationTitle("AboutRepository".localize())
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        // All store updates (including erase and discard) change the numbers.
        .onReceive(NotificationCenter.default.publisher(for: .passwordStoreUpdated)) { _ in
            Task { await load() }
        }
    }

    private func load() async {
        statistics = await Task.detached(priority: .userInitiated) {
            Self.makeStatistics(store: .shared)
        }.value
    }

    private nonisolated static func makeStatistics(store: PasswordStore) -> Statistics {
        let numberFormatter = NumberFormatter()
        numberFormatter.numberStyle = .decimal
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short
        return Statistics(
            passwords: numberFormatter.string(from: NSNumber(value: store.numberOfPasswords)) ?? "",
            size: ByteCountFormatter.string(fromByteCount: Int64(store.sizeOfRepositoryByteCount), countStyle: .file),
            localCommits: String(store.numberOfLocalCommits),
            lastSynced: store.lastSyncedTime.map { dateFormatter.string(from: $0) } ?? "SyncAgain?".localize(),
            commits: store.numberOfCommits.map(String.init) ?? "ValueNotAvailable".localize()
        )
    }
}
