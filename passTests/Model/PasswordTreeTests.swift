import CoreData
import XCTest

@testable import passKit
@testable import Pass

final class PasswordTreeTests: XCTestCase {
    private var controller: PersistenceController!
    private var context: NSManagedObjectContext { controller.viewContext() }

    override func setUp() {
        super.setUp()
        controller = PersistenceController.forUnitTests()
    }

    override func tearDown() {
        controller = nil
        super.tearDown()
    }

    @discardableResult
    private func insert(_ path: String, synced: Bool = true) -> PasswordEntity {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let entity = PasswordEntity.insert(name: name, path: path, isDir: false, into: context)
        entity.isSynced = synced
        return entity
    }

    private func titles(_ sections: [PasswordSection]) -> [[String]] {
        sections.map { $0.entries.map(\.title) }
    }

    func testEmptyStoreProducesNoSections() {
        XCTAssertTrue(PasswordTree.sections(from: []).isEmpty)
    }

    func testSectionsGroupByInitialLetter() {
        let entities = [insert("bank.gpg"), insert("apple.gpg"), insert("avast.gpg")]

        let sections = PasswordTree.sections(from: entities)

        XCTAssertEqual(sections.map(\.title), ["A", "B"])
        XCTAssertEqual(titles(sections), [["apple", "avast"], ["bank"]])
    }

    func testNonLetterNamesGoToTheLastSection() {
        let entities = [insert("1password.gpg"), insert("zeta.gpg")]

        let sections = PasswordTree.sections(from: entities)

        XCTAssertEqual(sections.last?.title, "#")
        XCTAssertEqual(sections.last?.entries.map(\.title), ["1password"])
    }

    func testSectionsGroupUnicodeNames() {
        let entities = [insert("🔑 keys.gpg"), insert("Émile.gpg"), insert("微信.gpg"), insert("email.gpg")]

        let sections = PasswordTree.sections(from: entities)

        XCTAssertEqual(sections.reduce(0) { $0 + $1.entries.count }, 4)
        XCTAssertFalse(sections.contains { $0.entries.isEmpty })
    }

    func testTreeSortStable() {
        let entities = [insert("work/github.gpg"), insert("home/github.gpg"), insert("misc/github.gpg")]

        let forward = PasswordTree.sections(from: entities).flatMap(\.entries).map(\.passwordEntity.path)
        let reversed = PasswordTree.sections(from: entities.reversed()).flatMap(\.entries).map(\.passwordEntity.path)

        XCTAssertEqual(forward, reversed)
    }

    func testUnsyncedFilterKeepsOnlyUnsyncedEntries() {
        let entities = [insert("a.gpg", synced: true), insert("b.gpg", synced: false)]

        let sections = PasswordTree.sections(from: entities, filter: .unsynced)

        XCTAssertEqual(titles(sections), [["b"]])
    }

    func testSearchMatchesNameWithDirectory() {
        let entities = [insert("work/github.gpg"), insert("home/router.gpg")]

        let sections = PasswordTree.sections(from: entities, search: "work")

        XCTAssertEqual(titles(sections), [["github"]])
    }

    func testSearchWithoutMatchProducesNoSections() {
        XCTAssertTrue(PasswordTree.sections(from: [insert("a.gpg")], search: "zzz").isEmpty)
    }

    func testSectionTitlesHiddenWhileSearchingOrWhenFew() {
        XCTAssertFalse(PasswordTree.showSectionTitles(sectionCount: 6, isSearching: false))
        XCTAssertTrue(PasswordTree.showSectionTitles(sectionCount: 7, isSearching: false))
        XCTAssertFalse(PasswordTree.showSectionTitles(sectionCount: 7, isSearching: true))
    }
}
