import passKit
import SwiftUI

struct FaviconView: View {
    let path: String
    /// True when favicon fetching is turned off: the letter tile is shown and nothing is loaded or downloaded.
    let hideImages: Bool
    var urlString: String?
    var size: CGFloat = 40

    @State private var image: UIImage?

    private struct LoadID: Hashable {
        let urlString: String?
        let hideImages: Bool
        let revision: Int
    }

    var body: some View {
        Group {
            if let image, !hideImages {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(initial)
                    .font(.system(size: size * 0.45, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
        .accessibilityHidden(true)
        .task(id: LoadID(urlString: urlString, hideImages: hideImages, revision: FaviconFetcher.shared.revision)) { await load() }
    }

    private var initial: String {
        let name = (path as NSString).lastPathComponent
        return name.first.map { String($0).uppercased() } ?? "?"
    }

    private func load() async {
        guard !hideImages else {
            image = nil
            return
        }
        let entity = PasswordStore.shared.fetchPasswordEntity(with: path)
        if let data = entity?.image, let cached = UIImage(data: data) {
            image = cached
            return
        }
        guard let urlString, let entity else {
            return
        }
        if let data = await FaviconDownloader.download(urlString: urlString), !Task.isCancelled, !Defaults.isHidePasswordImagesOn {
            image = UIImage(data: data)
            entity.image = data
        }
    }
}

#Preview("Favicon") {
    HStack {
        FaviconView(path: "work/github.com.gpg", hideImages: false)
        FaviconView(path: "mail.gpg", hideImages: false, size: 56)
    }
    .padding()
}
