import passKit
import UIKit

struct PasswordSection: Identifiable {
    let title: String
    let entries: [PasswordTableEntry]

    var id: String { title }
}

enum ListFilter {
    case all
    case unsynced
}

enum PasswordTree {
    static let hideSectionHeaderThreshold = 6

    /// Groups entries under the localized alphabetical index, like the old table view data source did.
    static func sections(from entities: [PasswordEntity], filter: ListFilter = .all, search: String = "") -> [PasswordSection] {
        // Entries with equal titles would otherwise end up in fetch order, which Core Data does not guarantee.
        let entries = entities.sorted { $0.path < $1.path }.map { PasswordTableEntry($0) }
        return buildSections(from: entries)
            .map { section in
                PasswordSection(title: section.title, entries: section.entries.filter { keep($0, filter: filter, search: search) })
            }
            .filter { !$0.entries.isEmpty }
    }

    static func showSectionTitles(sectionCount: Int, isSearching: Bool) -> Bool {
        !isSearching && sectionCount > hideSectionHeaderThreshold
    }

    private static func keep(_ entry: PasswordTableEntry, filter: ListFilter, search: String) -> Bool {
        if filter == .unsynced, entry.isSynced {
            return false
        }
        return search.isEmpty || entry.matches(search)
    }

    private static func buildSections(from entries: [PasswordTableEntry]) -> [PasswordSection] {
        let collation = UILocalizedIndexedCollation.current()
        let titles = collation.sectionIndexTitles
        var buckets = [[PasswordTableEntry]](repeating: [], count: titles.count)

        for entry in entries {
            let index = collation.section(for: entry, collationStringSelector: #selector(getter: PasswordTableEntry.title))
            buckets[index].append(entry)
        }

        return zip(titles, buckets).compactMap { title, bucket in
            guard !bucket.isEmpty else {
                return nil
            }
            let sorted = collation.sortedArray(from: bucket, collationStringSelector: #selector(getter: PasswordTableEntry.title))
            return PasswordSection(title: title, entries: sorted as! [PasswordTableEntry])
        }
    }
}
