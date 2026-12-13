import MessageUI
import passKit
import SwiftUI

@MainActor
struct AboutView: View {
    private let developerEmail = "developer@passforios.mssun.me"
    private let mailSubject = "Pass for iOS"

    @State private var isComposingMail = false

    var body: some View {
        List {
            Section {
                Link("Website".localize(), destination: URL(string: "https://github.com/mssun/pass-ios.git")!)
                Link("Help".localize(), destination: URL(string: "https://github.com/mssun/passforios/wiki")!)
                Button("ContactDeveloper".localize()) {
                    contactDeveloper()
                }
            }

            Section {
                NavigationLink("OpenSourceComponents".localize(), value: SettingsRoute.openSourceComponents)
                NavigationLink("SpecialThanks".localize(), value: SettingsRoute.specialThanks)
            } header: {
                Text("Acknowledgements".localize())
            } footer: {
                Text(versionText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 16)
            }
        }
        .navigationTitle("About".localize())
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isComposingMail) {
            MailComposeView(recipients: [developerEmail], subject: mailSubject)
                .ignoresSafeArea()
        }
    }

    private var versionText: String {
        "PassForIos".localize() + " \(Bundle.main.releaseVersionNumber ?? "") (\(Bundle.main.buildVersionNumber ?? ""))"
    }

    private func contactDeveloper() {
        if MFMailComposeViewController.canSendMail() {
            isComposingMail = true
        } else {
            Utils.copyToPasteboard(textToCopy: developerEmail)
            Task {
                await PromptCenter.shared.present(.notice(title: "CannotOpenMail".localize(), message: "CopiedEmail".localize(developerEmail)))
            }
        }
    }
}

private struct MailComposeView: UIViewControllerRepresentable {
    let recipients: [String]
    let subject: String
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(dismiss: { dismiss() })
    }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients(recipients)
        controller.setSubject(subject)
        controller.setMessageBody("", isHTML: false)
        return controller
    }

    func updateUIViewController(_: MFMailComposeViewController, context _: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let dismiss: () -> Void

        init(dismiss: @escaping () -> Void) {
            self.dismiss = dismiss
        }

        func mailComposeController(_: MFMailComposeViewController, didFinishWith _: MFMailComposeResult, error _: Error?) {
            dismiss()
        }
    }
}
