import SwiftUI

/// Hides the content while the app is not active, so the app switcher snapshot shows no passwords.
struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Rectangle()
                .fill(.regularMaterial)
                .ignoresSafeArea()
            if let icon = Self.appIcon {
                Image(uiImage: icon)
                    .clipShape(RoundedRectangle(cornerRadius: icon.size.height / 5, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }

    // The asset catalog compiler writes the icon file names into the built Info.plist.
    private static var appIcon: UIImage? {
        guard let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let name = (primary["CFBundleIconFiles"] as? [String])?.last else {
            return nil
        }
        return UIImage(named: name)
    }
}
