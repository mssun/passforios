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
    /// With the site layout, titles are the displayed site, so sections and sort order follow what is visible.
    static func sections(
        from entities: [PasswordEntity],
        filter: ListFilter = .all,
        search: String = "",
        layout: RowLayout = .nameAndFolder,
        metadata: [String: PasswordMetadata] = [:]
    ) -> [PasswordSection] {
        // Entries with equal titles would otherwise end up in fetch order, which Core Data does not guarantee.
        let entries = entities.sorted { $0.path < $1.path }.map { entity -> PasswordTableEntry in
            guard !entity.isDir else {
                return PasswordTableEntry(entity)
            }
            let display = RowDisplay.make(entityName: entity.name, folders: entity.getDirArray(), cached: metadata[entity.path], layout: layout)
            return PasswordTableEntry(entity, title: display.title, subtitle: display.subtitle)
        }
        return buildSections(from: entries, layout: layout)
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

    private static func buildSections(from entries: [PasswordTableEntry], layout: RowLayout) -> [PasswordSection] {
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
            return PasswordSection(title: title, entries: sort(bucket, layout: layout, collation: collation))
        }
    }

    private static func sort(_ bucket: [PasswordTableEntry], layout: RowLayout, collation: UILocalizedIndexedCollation) -> [PasswordTableEntry] {
        guard layout == .siteAndUsername else {
            let sorted = collation.sortedArray(from: bucket, collationStringSelector: #selector(getter: PasswordTableEntry.title))
            return sorted as! [PasswordTableEntry]
        }
        return bucket.sorted { lhs, rhs in
            let byTitle = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if byTitle != .orderedSame {
                return byTitle == .orderedAscending
            }
            let bySubtitle = lhs.subtitle.localizedCaseInsensitiveCompare(rhs.subtitle)
            if bySubtitle != .orderedSame {
                return bySubtitle == .orderedAscending
            }
            return lhs.passwordEntity.path < rhs.passwordEntity.path
        }
    }
}
