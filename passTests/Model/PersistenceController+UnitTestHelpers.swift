import Foundation

@testable import passKit

extension PersistenceController {
    static func forUnitTests() -> PersistenceController {
        PersistenceController(
            storeURL: URL(fileURLWithPath: "/dev/null"),
            repositoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        )
    }
}
