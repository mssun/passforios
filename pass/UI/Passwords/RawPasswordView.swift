import SwiftUI

struct RawPasswordView: View {
    let name: String
    let text: String

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("RawPasswordView") {
    NavigationStack {
        RawPasswordView(name: "github.com", text: "hunter2\nusername: me\nurl: github.com\n")
    }
}
