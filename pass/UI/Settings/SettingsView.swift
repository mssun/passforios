import SwiftUI

@MainActor
struct SettingsView: View {
    @Bindable var model: SettingsModel
    let passModel: PassModel
    let qrScanner: KeyQRScannerBuilder?

    init(model: SettingsModel? = nil, passModel: PassModel? = nil, qrScanner: KeyQRScannerBuilder? = nil) {
        self.model = model ?? .shared
        self.passModel = passModel ?? .shared
        self.qrScanner = qrScanner
    }

    var body: some View {
        NavigationStack(path: $model.path) {
            List {
                Section {
                    SyncStatusCard(model: model, passModel: passModel) {
                        model.open(.gitRepository)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                Section {
                    link("PasswordRepository", value: model.gitHost.isEmpty ? "NotSet".localize() : model.gitHost, route: .gitRepository)
                    link("PGPKey", value: model.pgpKeyLabel, route: .pgpKey)
                    link("SSHKey", value: model.sshKeyLabel, route: .sshKey)
                    if model.supportsYubiKey {
                        Toggle("YubiKey", isOn: $model.isYubiKeyEnabled)
                    }
                }

                Section {
                    link("General", route: .general)
                    link("PasscodeLock", value: model.hasPasscode ? "On".localize() : "Off".localize(), route: .passcode)
                    link("Advanced", route: .advanced)
                }

                Section {
                    link("About", route: .about)
                }
            }
            .navigationTitle("Settings".localize())
            .navigationDestination(for: SettingsRoute.self) { route in
                destination(for: route)
            }
            .onAppear { model.refresh() }
            .onChange(of: passModel.numberOfLocalCommits) { model.refresh() }
        }
    }

    private func link(_ titleKey: String, value: String? = nil, route: SettingsRoute) -> some View {
        NavigationLink(value: route) {
            if let value {
                LabeledContent(titleKey.localize(), value: value)
            } else {
                Text(titleKey.localize())
            }
        }
    }

    @ViewBuilder
    private func destination(for route: SettingsRoute) -> some View {
        switch route {
        case .gitRepository:
            GitRepositorySettingsView()
        case .gitConfig:
            GitConfigSettingsView()
        case .commitLogs:
            CommitLogsView()
        case .gitDiagnostics:
            GitDiagnosticsView(passModel: passModel)
        case .pgpKey:
            PGPKeySettingsView()
        case .importPGPKey:
            KeyImportFlowView(kind: .pgp, qrScanner: qrScanner)
        case .sshKey:
            SSHKeySettingsView()
        case .importSSHKey:
            KeyImportFlowView(kind: .sshPrivate, qrScanner: qrScanner)
        case .general:
            GeneralSettingsView()
        case .passcode:
            PasscodeSettingsView()
        case .advanced:
            AdvancedSettingsView()
        case .about:
            AboutView()
        case .aboutRepository:
            AboutRepositoryView()
        case .openSourceComponents:
            OpenSourceComponentsView()
        case .specialThanks:
            SpecialThanksView()
        }
    }
}

#Preview {
    SettingsView()
}
