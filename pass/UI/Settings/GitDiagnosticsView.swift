import passKit
import SwiftUI

@MainActor
struct GitDiagnosticsView: View {
    let passModel: PassModel
    @State private var model = GitDiagnosticsModel()

    var body: some View {
        ScrollView {
            Text(model.report)
                .font(.system(.footnote, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding()
        }
        .overlay {
            if model.isLoading, model.report.isEmpty {
                ProgressView()
            }
        }
        .navigationTitle("GitDiagnostics".localize())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("GitDiagnosticsCopy".localize()) {
                SecurePasteboard.shared.copy(textToCopy: model.report)
            }
            .disabled(model.report.isEmpty)
        }
        .task { await model.load(passModelCount: passModel.numberOfLocalCommits) }
    }
}
