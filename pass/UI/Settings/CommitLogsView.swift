import passKit
import SwiftUI

@MainActor
struct CommitLogsView: View {
    private struct Entry: Identifiable {
        let id = UUID()
        let author: String
        let date: String
        let message: String
    }

    @State private var entries: [Entry] = []

    var body: some View {
        List(entries) { entry in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.author)
                        .font(.headline)
                    Spacer()
                    Text(entry.date)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(entry.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
        }
        .navigationTitle("CommitLogs".localize())
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .passwordStoreUpdated)) { _ in
            Task { await load() }
        }
    }

    private func load() async {
        do {
            let commits = try PasswordStore.shared.getRecentCommits(count: 20)
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .medium
            entries = commits.map {
                Entry(author: $0.author?.name ?? "", date: formatter.string(from: $0.commitDate), message: $0.message?.trimmed ?? "")
            }
        } catch {
            entries = []
            await PromptCenter.shared.present(.error(error.localizedDescription))
        }
    }
}
