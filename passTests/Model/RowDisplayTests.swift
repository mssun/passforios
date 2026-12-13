import passKit
import XCTest

@testable import Pass

final class RowDisplayTests: XCTestCase {
    private func site(_ name: String, _ folders: [String] = [], _ cached: PasswordMetadata? = nil) -> RowDisplay {
        RowDisplay.make(entityName: name, folders: folders, cached: cached, layout: .siteAndUsername)
    }

    func testNameAndFolderLayoutIsUnchanged() {
        let cached = PasswordMetadata(username: "u", url: "https://example.com")
        let display = RowDisplay.make(entityName: "me", folders: ["Work", "production"], cached: cached, layout: .nameAndFolder)
        XCTAssertEqual(display, RowDisplay(title: "me", subtitle: "Work > production"))
        XCTAssertEqual(RowDisplay.make(entityName: "me", folders: [], cached: nil, layout: .nameAndFolder), RowDisplay(title: "me", subtitle: ""))
    }

    func testHostExtractionFromUrls() {
        XCTAssertEqual(FaviconURL.displayHost("https://www.login.example.com:8443/a?b"), "login.example.com")
        XCTAssertEqual(FaviconURL.displayHost("HTTP://Example.COM"), "example.com")
        XCTAssertEqual(FaviconURL.displayHost("example.com/path"), "example.com")
        XCTAssertEqual(FaviconURL.displayHost("  www.example.com  "), "example.com")
        XCTAssertNil(FaviconURL.displayHost(""))
    }

    func testSiteFromFolderAndUsernameFromName() {
        XCTAssertEqual(site("alice", ["example.com"]), RowDisplay(title: "example.com", subtitle: "alice"))
    }

    func testCachedMetadataWins() {
        let cached = PasswordMetadata(username: "alice@mail.com", url: "https://www.login.example.com:8443/a?b")
        XCTAssertEqual(site("alice", ["other.org"], cached), RowDisplay(title: "login.example.com", subtitle: "alice@mail.com"))
    }

    func testCachedUsernameWithoutUrlKeepsFolderSite() {
        let cached = PasswordMetadata(username: "real", url: nil)
        XCTAssertEqual(site("entry", ["example.com"], cached), RowDisplay(title: "example.com", subtitle: "real"))
    }

    func testEntryWithoutFolderOrUrlFallsBackToName() {
        XCTAssertEqual(site("lonely"), RowDisplay(title: "lonely", subtitle: ""))
        XCTAssertEqual(site("lonely", [], PasswordMetadata(username: "u", url: nil)), RowDisplay(title: "lonely", subtitle: "u"))
    }

    func testPlainFolderIsSubtitleWhenNoSiteIsKnown() {
        XCTAssertEqual(site("entry", ["work"]), RowDisplay(title: "entry", subtitle: "work"))
    }

    func testNestedFolderUsesOutermostHostname() {
        XCTAssertEqual(site("bob", ["login.example.com", "Work", "production"]), RowDisplay(title: "login.example.com", subtitle: "bob"))
        XCTAssertEqual(site("bob", ["example.com", "Work", "production"]).title, "example.com")
    }

    func testEqualTitleAndSubtitleFallBackToFolderOrEmpty() {
        XCTAssertEqual(site("Example.com", ["example.com"]), RowDisplay(title: "example.com", subtitle: ""))
        let cached = PasswordMetadata(username: "example.com", url: "https://example.com")
        XCTAssertEqual(site("x", ["Work", "example.com"], cached), RowDisplay(title: "example.com", subtitle: "Work > example.com"))
    }

    func testStoredValueMigration() {
        XCTAssertEqual(RowLayout(stored: nil), .nameAndFolder)
        XCTAssertEqual(RowLayout(stored: "folder"), .nameAndFolder)
        XCTAssertEqual(RowLayout(stored: "username"), .siteAndUsername)
        XCTAssertEqual(RowLayout(stored: "url"), .siteAndUsername)
        XCTAssertEqual(RowLayout(stored: "siteAndUsername"), .siteAndUsername)
        XCTAssertEqual(RowLayout(stored: "nameAndFolder"), .nameAndFolder)
        XCTAssertEqual(RowLayout(stored: "something-from-the-future"), .nameAndFolder)
    }
}
