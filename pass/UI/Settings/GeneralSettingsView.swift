import passKit
import SwiftUI

@Observable @MainActor
final class GeneralSettingsModel {
    var rememberPGPPassphrase = Defaults.isRememberPGPPassphraseOn {
        didSet {
            Defaults.isRememberPGPPassphraseOn = rememberPGPPassphrase
            if !rememberPGPPassphrase {
                AppKeychain.shared.removeAllContent(withPrefix: Globals.pgpKeyPassphrase)
            }
        }
    }

    var rememberGitCredentialPassphrase = Defaults.isRememberGitCredentialPassphraseOn {
        didSet {
            Defaults.isRememberGitCredentialPassphraseOn = rememberGitCredentialPassphrase
            if !rememberGitCredentialPassphrase {
                PasswordStore.shared.gitSSHPrivateKeyPassphrase = nil
                PasswordStore.shared.gitPassword = nil
            }
        }
    }

    var enableGPGID = Defaults.isEnableGPGIDOn {
        didSet { Defaults.isEnableGPGIDOn = enableGPGID }
    }

    var showFolders = Defaults.isShowFolderOn {
        didSet {
            Defaults.isShowFolderOn = showFolders
            NotificationCenter.default.post(name: .passwordDisplaySettingChanged, object: nil)
        }
    }

    var hidePasswordImages = Defaults.isHidePasswordImagesOn {
        didSet {
            Defaults.isHidePasswordImagesOn = hidePasswordImages
            NotificationCenter.default.post(name: .passwordDetailDisplaySettingChanged, object: nil)
        }
    }

    var hideUnknownFields = Defaults.isHideUnknownOn {
        didSet {
            Defaults.isHideUnknownOn = hideUnknownFields
            NotificationCenter.default.post(name: .passwordDetailDisplaySettingChanged, object: nil)
        }
    }

    var hideOTPFields = Defaults.isHideOTPOn {
        didSet {
            Defaults.isHideOTPOn = hideOTPFields
            NotificationCenter.default.post(name: .passwordDetailDisplaySettingChanged, object: nil)
        }
    }

    var autoCopyOTP = Defaults.autoCopyOTP {
        didSet { Defaults.autoCopyOTP = autoCopyOTP }
    }

    var searchScope = Defaults.searchDefault ?? .all {
        didSet { Defaults.searchDefault = searchScope }
    }
}

@MainActor
struct GeneralSettingsView: View {
    @State private var model = GeneralSettingsModel()

    var body: some View {
        Form {
            Section {
                NavigationLink(value: SettingsRoute.aboutRepository) {
                    Text("AboutRepository".localize())
                }
            }

            Section {
                Toggle("RememberPgpKeyPassphrase".localize(), isOn: $model.rememberPGPPassphrase)
                Toggle("RememberGitCredentialPassphrase".localize(), isOn: $model.rememberGitCredentialPassphrase)
            }

            Section {
                Toggle("EnableGPGID".localize(), isOn: $model.enableGPGID)
                Toggle("ShowFolders".localize(), isOn: $model.showFolders)
                explainedToggle("HidePasswordImages", explanation: "HidePasswordImagesExplanation.".localize(), isOn: $model.hidePasswordImages)
                explainedToggle("HideUnknownFields", explanation: "HideUnknownFieldsExplanation.".localize(), isOn: $model.hideUnknownFields)
                explainedToggle(
                    "HideOtpFields",
                    explanation: "HideOtpFieldsExplanation.".localize(Constants.OTP_KEYWORDS.joined(separator: ", ")),
                    isOn: $model.hideOTPFields
                )
                explainedToggle("AutoCopyOTP", explanation: "AutoCopyOTPExplanation.".localize(), isOn: $model.autoCopyOTP)
                Picker("DefaultSearchScope".localize(), selection: $model.searchScope) {
                    ForEach(SearchBarScope.allCases, id: \.self) { scope in
                        Text(scope.localizedName).tag(scope)
                    }
                }
            }
        }
        .navigationTitle("General".localize())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func explainedToggle(_ titleKey: String, explanation: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Button {
                Task { await PromptCenter.shared.present(.notice(title: titleKey.localize(), message: explanation)) }
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(titleKey.localize())
            Toggle(titleKey.localize(), isOn: isOn)
        }
    }
}
