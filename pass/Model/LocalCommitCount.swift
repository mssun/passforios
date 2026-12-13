import Foundation
import os
import passKit

extension PasswordStore {
    private static let gitLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "pass", category: "git")

    /// Nil when the count cannot be determined, so the UI can tell "unknown" apart from "no local commits".
    func localCommitCount() -> Int? {
        do {
            return try numberOfLocalCommitsThrowing()
        } catch {
            Self.gitLogger.error("local commit count failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}
