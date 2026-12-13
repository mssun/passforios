import passKit

/// What a list row (and the detail header) shows as its two lines.
struct RowDisplay: Equatable {
    let title: String
    let subtitle: String

    /// In the site layout, entries are expected to be named after the account inside a folder named after the site
    /// (`example.com/username`). Whatever is known about the site and username wins; the entry name stands in for the
    /// username when the title came from a site, and a line never repeats the other one.
    static func make(entityName: String, folders: [String], cached: PasswordMetadata?, layout: RowLayout) -> RowDisplay {
        let folderText = folders.joined(separator: " > ")
        guard layout == .siteAndUsername else {
            return RowDisplay(title: entityName, subtitle: folderText)
        }
        let site = cached?.url.flatMap(FaviconURL.displayHost) ?? FaviconURL.domainGuess(fromFolders: folders)
        let username = cached?.username.flatMap { $0.isEmpty ? nil : $0 }
        let title = site ?? entityName
        let preferred = username ?? (site == nil ? nil : entityName)
        let subtitle = [preferred, folderText].lazy
            .compactMap { $0 }
            .first { !$0.isEmpty && $0.caseInsensitiveCompare(title) != .orderedSame }
        return RowDisplay(title: title, subtitle: subtitle ?? "")
    }
}
