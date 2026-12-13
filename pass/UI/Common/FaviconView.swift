import FavIcon
import passKit
import SwiftUI

struct FaviconView: View {
    let path: String
    let hideImages: Bool
    var urlString: String?
    var size: CGFloat = 40

    @State private var image: UIImage?

    var body: some View {
        if !hideImages {
            Group {
                if let image {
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
            .task(id: urlString) { await load() }
        }
    }

    private var initial: String {
        let name = (path as NSString).lastPathComponent
        return name.first.map { String($0).uppercased() } ?? "?"
    }

    private func load() async {
        let entity = PasswordStore.shared.fetchPasswordEntity(with: path)
        if let data = entity?.image, let cached = UIImage(data: data) {
            image = cached
            return
        }
        guard let urlString, let entity else {
            return
        }
        if let downloaded = await download(urlString: Self.normalized(urlString)) {
            image = downloaded
            entity.image = downloaded.jpegData(compressionQuality: 1)
        }
    }

    private func download(urlString: String) async -> UIImage? {
        await withCheckedContinuation { continuation in
            do {
                try FavIcon.downloadPreferred(urlString) { result in
                    if case let .success(image) = result {
                        continuation.resume(returning: image)
                    } else {
                        continuation.resume(returning: nil)
                    }
                }
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    // Same rules the detail screen has always used: prefer https, and add a scheme when missing.
    static func normalized(_ urlString: String) -> String {
        let lowercased = urlString.lowercased()
        if lowercased.hasPrefix("http://") {
            return urlString.replacingOccurrences(of: "http://", with: "https://", options: .caseInsensitive, range: urlString.range(of: "http://"))
        }
        if lowercased.hasPrefix("https://") {
            return urlString
        }
        return "https://\(urlString)"
    }
}

#Preview("Favicon") {
    HStack {
        FaviconView(path: "work/github.com.gpg", hideImages: false)
        FaviconView(path: "mail.gpg", hideImages: false, size: 56)
    }
    .padding()
}
