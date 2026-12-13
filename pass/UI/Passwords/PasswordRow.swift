import passKit
import SwiftUI

struct PasswordRow: View {
    let entry: PasswordTableEntry
    let hideImages: Bool
    var subtitleMode: RowSubtitle = .folder

    private var subtitle: String {
        let cache = PasswordMetadataCache.shared
        return subtitleMode.text(
            name: entry.passwordEntity.name,
            folders: entry.passwordEntity.getDirArray(),
            metadata: cache.metadata(for: entry.passwordEntity.path)
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(entry.isDir ? .body.weight(.medium) : .body)
                    .lineLimit(1)
                if !entry.isDir, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if entry.isDir {
                Text("\(entry.passwordEntity.children.count)")
                    .foregroundStyle(.secondary)
            } else if !entry.isSynced {
                Text("↻")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Unsynced")
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var leading: some View {
        if entry.isDir {
            Image(systemName: "folder")
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 32, height: 32)
        } else {
            FaviconView(path: entry.passwordEntity.path, hideImages: hideImages, size: 32)
        }
    }
}
