import passKit
import SwiftUI

struct DetailHero: View {
    let title: String
    let path: String
    let folder: String
    let isSynced: Bool
    let urlString: String?
    let hideImages: Bool

    var body: some View {
        VStack(spacing: 8) {
            FaviconView(path: path, hideImages: hideImages, urlString: urlString, size: 72)
            Text(isSynced ? title : "\(title) ↻")
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            if !folder.isEmpty {
                Text(folder)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

#Preview("DetailHero") {
    DetailHero(title: "github.com", path: "work/github.com.gpg", folder: "work", isSynced: false, urlString: nil, hideImages: false)
        .padding()
}
