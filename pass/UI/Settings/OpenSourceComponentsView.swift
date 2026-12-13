import SwiftUI

struct OpenSourceComponentsView: View {
    private struct Component: Identifiable {
        let name: String
        let repository: String
        let license: String

        var id: String { name }
    }

    private static let components = [
        Component(name: "FavIcon", repository: "https://github.com/bitserf/FavIcon", license: "https://github.com/bitserf/FavIcon/blob/master/LICENSE"),
        Component(name: "GopenPGP", repository: "https://gopenpgp.org/", license: "https://github.com/ProtonMail/gopenpgp/blob/master/LICENSE"),
        Component(name: "KeychainAccess", repository: "https://github.com/kishikawakatsumi/KeychainAccess", license: "https://github.com/kishikawakatsumi/KeychainAccess/blob/master/LICENSE"),
        Component(name: "ObjectiveGit", repository: "https://github.com/libgit2/objective-git", license: "https://github.com/libgit2/objective-git/blob/master/LICENSE"),
        Component(name: "ObjectivePGP", repository: "https://github.com/krzyzanowskim/ObjectivePGP", license: "https://github.com/krzyzanowskim/ObjectivePGP/blob/master/LICENSE.txt"),
        Component(name: "OneTimePassword", repository: "https://github.com/mattrubin/OneTimePassword", license: "https://github.com/mattrubin/OneTimePassword/blob/develop/LICENSE.md"),
        Component(name: "SVProgressHUD", repository: "https://github.com/SVProgressHUD/SVProgressHUD", license: "https://github.com/SVProgressHUD/SVProgressHUD/blob/master/LICENSE"),
        Component(name: "SwiftyUserDefaults", repository: "https://github.com/radex/SwiftyUserDefaults", license: "https://github.com/radex/SwiftyUserDefaults/blob/master/LICENSE"),
        Component(name: "EFF's Wordlists", repository: "https://www.eff.org/deeplinks/2016/07/new-wordlists-random-passphrases", license: "http://creativecommons.org/licenses/by/3.0"),
    ]

    var body: some View {
        List(Self.components) { component in
            HStack {
                if let repository = URL(string: component.repository) {
                    Link(component.name, destination: repository)
                } else {
                    Text(component.name)
                }
                Spacer()
                if let license = URL(string: component.license) {
                    Link(destination: license) {
                        Image(systemName: "info.circle")
                    }
                    .accessibilityLabel("\(component.name) license")
                }
            }
        }
        .navigationTitle("OpenSourceComponents".localize())
        .navigationBarTitleDisplayMode(.inline)
    }
}
