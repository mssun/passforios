import passKit
import SwiftUI

struct SpecialThanksView: View {
    private struct Entry: Identifiable {
        let title: String
        let link: String

        var id: String { link }
    }

    private var entries: [Entry] {
        [
            Entry(title: "Contributors".localize(), link: "https://github.com/mssun/passforios/graphs/contributors"),
            Entry(title: "Password Store", link: "https://passwordstore.org"),
            Entry(title: "Icon8", link: "https://icons8.com"),
            Entry(title: "FlatIcon", link: "https://www.flaticon.com"),
        ]
    }

    var body: some View {
        List(entries) { entry in
            if let url = URL(string: entry.link) {
                Link(entry.title, destination: url)
            }
        }
        .navigationTitle("SpecialThanks".localize())
        .navigationBarTitleDisplayMode(.inline)
    }
}
