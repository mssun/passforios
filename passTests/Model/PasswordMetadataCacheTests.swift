import passKit
import XCTest

@testable import Pass

@MainActor
final class PasswordMetadataCacheTests: XCTestCase {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("metadata.json")
    }

    func testEncodeDecodeRoundTrip() throws {
        let entries = ["a/b.gpg": PasswordMetadata(username: "me", url: "https://example.com"), "c.gpg": PasswordMetadata()]
        let data = try XCTUnwrap(PasswordMetadataCache.encode(entries))
        XCTAssertEqual(PasswordMetadataCache.decode(data), entries)
        XCTAssertNil(PasswordMetadataCache.decode(Data("nonsense".utf8)))
    }

    func testRecordPersistsAndReloads() {
        let file = temporaryFile()
        let cache = PasswordMetadataCache(fileURL: file, isEnabled: { true })
        cache.record(path: "a.gpg", metadata: PasswordMetadata(username: "me", url: nil))
        let reloaded = PasswordMetadataCache(fileURL: file, isEnabled: { true })
        XCTAssertEqual(reloaded.metadata(for: "a.gpg")?.username, "me")
    }

    func testDisabledCacheRecordsNothing() {
        let cache = PasswordMetadataCache(fileURL: temporaryFile(), isEnabled: { false })
        cache.record(path: "a.gpg", metadata: PasswordMetadata(username: "me", url: nil))
        XCTAssertTrue(cache.isEmpty)
    }

    func testRemovePruneAndRemoveAll() {
        let file = temporaryFile()
        let cache = PasswordMetadataCache(fileURL: file, isEnabled: { true })
        for path in ["a.gpg", "b.gpg", "c.gpg"] {
            cache.record(path: path, metadata: PasswordMetadata(username: path, url: nil))
        }
        cache.remove(path: "a.gpg")
        XCTAssertNil(cache.metadata(for: "a.gpg"))
        cache.prune(keeping: ["b.gpg"])
        XCTAssertEqual(Set(cache.entries.keys), ["b.gpg"])
        XCTAssertEqual(PasswordMetadataCache(fileURL: file, isEnabled: { true }).entries.count, 1)
        cache.removeAll()
        XCTAssertTrue(cache.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testSubtitleSelection() {
        let folders = ["Proton", "login.example.com"]
        let cached = PasswordMetadata(username: "real-user", url: "https://example.com/login/")
        XCTAssertEqual(RowSubtitle.folder.text(name: "me", folders: folders, metadata: cached), "Proton > login.example.com")
        XCTAssertEqual(RowSubtitle.username.text(name: "me", folders: folders, metadata: cached), "real-user")
        XCTAssertEqual(RowSubtitle.username.text(name: "me", folders: folders, metadata: nil), "me")
        XCTAssertEqual(RowSubtitle.username.text(name: "me", folders: folders, metadata: PasswordMetadata()), "me")
        XCTAssertEqual(RowSubtitle.url.text(name: "me", folders: folders, metadata: cached), "example.com/login")
        XCTAssertEqual(RowSubtitle.url.text(name: "me", folders: folders, metadata: nil), "login.example.com")
        XCTAssertEqual(RowSubtitle.url.text(name: "me", folders: ["work"], metadata: nil), "")
    }
}
