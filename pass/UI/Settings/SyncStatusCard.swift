import SwiftUI

struct SyncStatusCard: View {
    let model: SettingsModel
    let passModel: PassModel
    var onConfigure: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            VStack(spacing: 6) {
                row("LastSynced".localize(), model.lastSyncedText)
                row("LocalCommits".localize(), passModel.numberOfLocalCommits.map(String.init) ?? "—")
            }
            .font(.subheadline)
            syncButton
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 24)
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.title2)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if model.hasRepository, !model.gitHost.isEmpty {
                    Text(model.gitHost)
                        .font(.headline)
                    Text([model.authenticationText, model.gitPath, model.branchName].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text("NotSet".localize())
                        .font(.headline)
                    Button("PasswordRepository".localize(), action: onConfigure)
                        .font(.footnote)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var syncButton: some View {
        Button {
            Task { await passModel.sync() }
        } label: {
            HStack(spacing: 8) {
                if passModel.syncState == .syncing {
                    ProgressView()
                }
                Text("SyncNow".localize())
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassCapsule)
        .disabled(passModel.syncState == .syncing)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
    }
}
