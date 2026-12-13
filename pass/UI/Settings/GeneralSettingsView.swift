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

    // Stored under the old app's "hide images" key, so the sense is inverted here.
    var fetchFavicons = !Defaults.isHidePasswordImagesOn {
        didSet {
            Defaults.isHidePasswordImagesOn = !fetchFavicons
            if !fetchFavicons {
                FaviconFetcher.shared.cancel()
            }
            NotificationCenter.default.post(name: .passwordDisplaySettingChanged, object: nil)
            NotificationCenter.default.post(name: .passwordDetailDisplaySettingChanged, object: nil)
        }
    }

    var rowLayout = RowLayout.current {
        didSet {
            RowLayout.current = rowLayout
            if !rowLayout.needsMetadata {
                PasswordMetadataCache.shared.removeAll()
            }
            NotificationCenter.default.post(name: .passwordDisplaySettingChanged, object: nil)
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
                explainedToggle("FetchFavicons", explanation: "FetchFaviconsExplanation.".localize(), isOn: $model.fetchFavicons)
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

            Section {
                Picker("RowLayout".localize(), selection: $model.rowLayout) {
                    ForEach(RowLayout.allCases, id: \.self) { option in
                        Text(option.localizedName).tag(option)
                    }
                }
                if model.rowLayout.needsMetadata {
                    Button("ClearCachedMetadata".localize(), role: .destructive) {
                        PasswordMetadataCache.shared.removeAll()
                    }
                }
            } footer: {
                if model.rowLayout.needsMetadata {
                    Text("RowLayoutFooter.".localize())
                }
            }

            if model.fetchFavicons {
                FetchAllFaviconsSection()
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

@MainActor
private struct FetchAllFaviconsSection: View {
    private let fetcher = FaviconFetcher.shared
    @State private var replaceExisting = false

    var body: some View {
        Section {
            switch fetcher.state {
            case .idle:
                replaceToggle
                fetchButton
            case let .running(progress):
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: progress.fraction)
                    Text("FaviconProgress.".localize(progress.processed, progress.total))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Button("Cancel".localize(), role: .cancel) { fetcher.cancel() }
            case let .finished(progress, ending):
                Text(summary(progress, ending))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                replaceToggle
                fetchButton
            }
            if !fetcher.isRunning {
                Button("RemoveAllFavicons".localize(), role: .destructive) { removeAll() }
            }
        } footer: {
            Text("FetchAllFaviconsFooter.".localize())
        }
    }

    private var replaceToggle: some View {
        Toggle("ReplaceExistingFavicons".localize(), isOn: $replaceExisting)
    }

    private func removeAll() {
        Task {
            let answer = await PromptCenter.shared.present(.confirm(
                title: "RemoveAllFavicons".localize(),
                message: "RemoveAllFaviconsMessage.".localize(),
                confirmTitle: "Remove".localize(),
                destructive: true
            ))
            if answer == .confirmed {
                fetcher.removeAllIcons()
                fetcher.reset()
            }
        }
    }

    private var fetchButton: some View {
        Button("FetchAllFavicons".localize()) {
            let model = PassModel.shared
            let session = PassphraseSession()
            fetcher.start(replaceExisting: replaceExisting) { path in try await model.decrypt(path: path, session: session) }
        }
    }

    private func summary(_ progress: FaviconProgress, _ ending: FaviconFetcher.Ending) -> String {
        let key = switch ending {
        case .completed: "FaviconResult."
        case .cancelled: "FaviconResultCancelled."
        case .stopped: "FaviconResultStopped."
        }
        return String(format: key.localize(), progress.fetched, progress.failed, progress.skipped)
    }
}

private extension RowLayout {
    var localizedName: String {
        switch self {
        case .nameAndFolder: "RowLayoutNameAndFolder".localize()
        case .siteAndUsername: "RowLayoutSiteAndUsername".localize()
        }
    }
}
