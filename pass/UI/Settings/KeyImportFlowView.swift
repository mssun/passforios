import passKit
import SwiftUI

/// Builds the camera view for scanning key QR codes. `check` and `didFinish` mirror
/// `QRScannerControllerDelegate.checkScannedOutput(line:)` / `handleScannedOutput(line:)`.
typealias KeyQRScannerBuilder = (
    _ check: @escaping (String) -> (accepted: Bool, message: String),
    _ didFinish: @escaping () -> Void,
    _ onCancel: @escaping () -> Void
) -> AnyView

extension KeySlot: Identifiable {
    var id: Self { self }
}

@MainActor
struct KeyImportFlowView: View {
    let qrScanner: KeyQRScannerBuilder?

    @State private var model: KeyImportModel
    @State private var pickingSlot: KeySlot?
    @State private var scanningSlot: KeySlot?
    @Environment(\.dismiss) private var dismiss

    init(kind: KeyKind, qrScanner: KeyQRScannerBuilder? = nil) {
        self.qrScanner = qrScanner
        _model = State(initialValue: KeyImportModel(kind: kind))
    }

    var body: some View {
        Form {
            Section {
                Picker("KeySource".localize(), selection: $model.source) {
                    ForEach(availableSources) { choice in
                        Text(label(for: choice)).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                if let explanation = explanation {
                    Text(explanation)
                }
            }

            ForEach(model.slots, id: \.self) { slot in
                Section {
                    content(for: slot)
                } header: {
                    Text(slot.titleKey.localize())
                } footer: {
                    if slot == .pgpPrivate, !model.isRequired(.pgpPrivate) {
                        Text("YubiKey")
                    }
                }
            }

            if let error = model.error {
                Section {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button {
                    Task { await runImport() }
                } label: {
                    HStack {
                        Text("Import".localize())
                        Spacer()
                        if model.isImporting {
                            ProgressView()
                        }
                    }
                }
                .disabled(model.isImporting)
            }
        }
        .navigationTitle(kindTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $pickingSlot) { slot in
            DocumentPicker { url in
                model.pickFile(url, for: slot)
            }
        }
        .fullScreenCover(item: $scanningSlot) { _ in
            if let qrScanner {
                qrScanner(
                    { model.scan(segment: $0) },
                    {
                        model.finishScan()
                        scanningSlot = nil
                    },
                    { scanningSlot = nil }
                )
                .ignoresSafeArea()
            }
        }
    }

    private var availableSources: [KeySourceChoice] {
        KeySourceChoice.allCases.filter { $0 != .qr || qrScanner != nil }
    }

    private var kindTitle: String {
        (model.kind == .pgp ? "PGPKey" : "SSHKey").localize()
    }

    private func label(for choice: KeySourceChoice) -> String {
        switch choice {
        case .file:
            "KeySourceFile".localize()
        case .url:
            "KeySourceURL".localize()
        case .armor:
            "KeySourcePaste".localize()
        case .qr:
            "KeySourceQR".localize()
        }
    }

    private var explanation: String? {
        guard model.kind == .sshPrivate else {
            return nil
        }
        switch model.source {
        case .armor, .qr:
            return "SshAsciiArmorCopyExplanation.".localize()
        case .url:
            return "SshAsciiArmorServerExplanation.".localize()
        case .file:
            return "SshAsciiArmorFileExplanation.".localize()
        }
    }

    @ViewBuilder
    private func content(for slot: KeySlot) -> some View {
        switch model.source {
        case .file:
            Button {
                pickingSlot = slot
            } label: {
                HStack {
                    Text(model.input(for: slot).fileName ?? "SelectFile".localize())
                        .foregroundStyle(model.input(for: slot).fileName == nil ? .secondary : .primary)
                    Spacer()
                    Image(systemName: "folder")
                }
            }
        case .url:
            TextField(slot.urlPlaceholderKey.localize(), text: binding(slot, \.urlText))
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        case .armor:
            armorEditor(for: slot)
        case .qr:
            Button {
                model.beginScan(slot: slot)
                scanningSlot = slot
            } label: {
                HStack {
                    Text((slot == .pgpPublic ? "ScanPublicKeyQrCodes" : "ScanPrivateKeyQrCodes").localize())
                    Spacer()
                    if !model.input(for: slot).armorText.isEmpty {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
            }
        }
    }

    private func armorEditor(for slot: KeySlot) -> some View {
        TextEditor(text: armorBinding(slot))
            .font(.system(.footnote, design: .monospaced))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .frame(minHeight: 140)
    }

    private func binding(_ slot: KeySlot, _ keyPath: WritableKeyPath<SlotInput, String>) -> Binding<String> {
        Binding(
            get: { model.input(for: slot)[keyPath: keyPath] },
            set: { model.inputs[slot, default: SlotInput()][keyPath: keyPath] = $0 }
        )
    }

    // SwiftUI cannot intercept a paste, so a jump to exactly the pasteboard content is re-copied through
    // SecurePasteboard to have the clipboard cleared after 45 seconds.
    private func armorBinding(_ slot: KeySlot) -> Binding<String> {
        Binding(
            get: { model.input(for: slot).armorText },
            set: { newValue in
                if !newValue.isEmpty, newValue == UIPasteboard.general.string {
                    SecurePasteboard.shared.copy(textToCopy: newValue)
                }
                model.inputs[slot, default: SlotInput()].armorText = newValue
            }
        )
    }

    private func runImport() async {
        let prompts = PromptCenter.shared
        if model.needsInsecureURLConfirmation {
            let answer = await prompts.present(.confirm(title: "HttpNotSecure".localize(), message: "ReallyUseHttp?".localize(), confirmTitle: "Yes".localize(), destructive: true))
            guard answer == .confirmed else {
                return
            }
        }
        do {
            try await model.importKey()
        } catch let error as KeyImportError {
            model.error = nil
            await prompts.present(.error(error.message, title: error.title))
            return
        } catch {
            model.error = nil
            await prompts.present(.error(error.localizedDescription))
            return
        }
        dismiss()
        if let notice = model.afterImportNotice {
            await prompts.present(.notice(title: notice.title, message: notice.message))
        }
    }
}

#Preview("PGP") {
    NavigationStack {
        KeyImportFlowView(kind: .pgp)
    }
}

#Preview("SSH") {
    NavigationStack {
        KeyImportFlowView(kind: .sshPrivate)
    }
}
