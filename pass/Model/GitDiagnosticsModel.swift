import Foundation
import Observation
import passKit

@MainActor
@Observable
final class GitDiagnosticsModel {
    private(set) var report = ""
    private(set) var isLoading = false

    func load(passModelCount: Int?) async {
        isLoading = true
        defer { isLoading = false }
        let gitReport = await Task.detached(priority: .userInitiated) {
            let store = PasswordStore.shared
            var lines = [store.gitDiagnosticReport(), "", "== Counts =="]
            do {
                lines.append("numberOfLocalCommitsThrowing: \(try store.numberOfLocalCommitsThrowing())")
            } catch {
                lines.append("numberOfLocalCommitsThrowing error: \(error)")
            }
            lines.append("numberOfLocalCommits (non-throwing): \(store.numberOfLocalCommits)")
            lines.append("unsynced entities (Core Data): \(store.fetchUnsyncedPasswords().count)")
            return lines.joined(separator: "\n")
        }.value
        let shown = passModelCount.map(String.init) ?? "nil"
        report = gitReport + "\nPassModel.numberOfLocalCommits (badge and settings card): \(shown)"
    }
}
