import passKit
import SwiftUI

struct SyncButton: View {
    let model: PassModel

    var body: some View {
        Button {
            Task { await model.sync() }
        } label: {
            ZStack {
                if model.syncState == .syncing {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
            }
            .overlay(alignment: .topTrailing) {
                if model.numberOfLocalCommits > 0 {
                    Text("\(model.numberOfLocalCommits)")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.red, in: Capsule())
                        .offset(x: 10, y: -8)
                }
            }
        }
        .disabled(model.syncState == .syncing)
        .accessibilityLabel("SyncingPasswordStore".localize())
    }
}
