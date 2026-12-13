import passKit
import SwiftUI

struct SecureRevealField: View {
    let label: String
    let value: String
    @Binding var revealed: Bool
    var colorize = true

    var body: some View {
        Button {
            revealed.toggle()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                content
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(revealed ? value : "")
        .accessibilityHint(revealed ? "Conceal".localize() : "Reveal".localize())
    }

    @ViewBuilder
    private var content: some View {
        if revealed {
            Text(colorize ? Self.colored(value) : AttributedString(value))
        } else {
            Text(Globals.passwordDots)
        }
    }

    static func colored(_ plain: String) -> AttributedString {
        let attributed = Utils.attributedPassword(plainPassword: plain)
        var result = AttributedString()
        attributed.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: attributed.length)) { color, range, _ in
            var piece = AttributedString(attributed.attributedSubstring(from: range).string)
            if let color = color as? UIColor {
                piece.foregroundColor = Color(color)
            }
            result += piece
        }
        return result
    }
}

#Preview("SecureRevealField") {
    @Previewable @State var revealed = false
    SecureRevealField(label: "Password", value: "abc123!?", revealed: $revealed)
        .padding()
}
