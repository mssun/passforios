import passKit
import SwiftUI

@MainActor
struct PasswordEditorView: View {
    @State private var model: PasswordEditorModel
    @State private var showPassword: Bool
    @State private var isScanning = false
    @State private var keyRequest: KeyChoiceRequest?
    @State private var isSaving = false

    private let onSaved: (PasswordEntity?) -> Void
    private let onDeleted: () -> Void
    private let prompts = PromptCenter.shared
    private let toasts = ToastCenter.shared

    @Environment(\.dismiss) private var dismiss

    init(
        mode: PasswordEditorModel.Mode,
        password: Password? = nil,
        folder: String = "",
        onSaved: @escaping (PasswordEntity?) -> Void = { _ in },
        onDeleted: @escaping () -> Void = {}
    ) {
        let editorModel = PasswordEditorModel(mode: mode, password: password, folder: folder)
        _model = State(initialValue: editorModel)
        _showPassword = State(initialValue: !editorModel.isEditing)
        self.onSaved = onSaved
        self.onDeleted = onDeleted
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Name".localize()) {
                    TextField("Name".localize(), text: $model.name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Folder", text: $model.folder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                passwordSection
                if model.showGeneratorSettings {
                    Section {
                        GeneratorCard(generator: $model.generator, onChange: { regenerate() }, onRegenerate: { regenerate() })
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                Section {
                    TextEditor(text: $model.additions)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 120)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Additions".localize())
                } footer: {
                    Text("UseKeyValueFormat.".localize())
                }
                Section {
                    Button("AddOneTimePassword".localize(), systemImage: "qrcode.viewfinder") {
                        isScanning = true
                    }
                }
                if model.isEditing {
                    Section {
                        Button("DeletePassword".localize(), role: .destructive) {
                            Task { await delete() }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(model.isEditing ? "Edit Password".localize() : "Add Password".localize())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel".localize()) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save".localize()) {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                }
            }
            .keyChoiceDialog($keyRequest)
        }
        .fullScreenCover(isPresented: $isScanning) {
            OTPScanView(onScan: { line in
                isScanning = false
                Task { await applyOTP(line) }
            }, onCancel: { isScanning = false })
        }
        .onDisappear { model.persistGenerator() }
    }

    private var passwordSection: some View {
        @Bindable var model = model
        return Section("Password".localize()) {
            HStack {
                Group {
                    if showPassword {
                        TextField("Password".localize(), text: $model.password)
                    } else {
                        SecureField("Password".localize(), text: $model.password)
                    }
                }
                .font(.system(.body, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                Button(showPassword ? "Conceal".localize() : "Reveal".localize(), systemImage: showPassword ? "eye.slash" : "eye") {
                    showPassword.toggle()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                Button("Regenerate", systemImage: "dice") {
                    regenerate()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                Button("PasswordGeneratorFlavor".localize(), systemImage: "slider.horizontal.3") {
                    model.showGeneratorSettings.toggle()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
        }
    }

    // MARK: - Actions

    private func regenerate(overwriteOTP: Bool = false) {
        switch model.generate(overwriteOTP: overwriteOTP) {
        case .generated:
            showPassword = true
        case .needsOverwriteConfirmation:
            Task {
                let answer = await prompts.present(.confirm(
                    title: "Overwrite?".localize(),
                    message: "OverwriteOtpConfiguration?".localize(),
                    confirmTitle: "Yes".localize(),
                    destructive: true
                ))
                if answer == .confirmed {
                    regenerate(overwriteOTP: true)
                }
            }
        }
    }

    private func applyOTP(_ otpauth: String, overwrite: Bool = false) async {
        guard !model.applyOTP(from: otpauth, overwrite: overwrite) else {
            return
        }
        let answer = await prompts.present(.confirm(
            title: "Overwrite?".localize(),
            message: "OverwriteOtpConfiguration?".localize(),
            confirmTitle: "Yes".localize(),
            destructive: true
        ))
        if answer == .confirmed {
            await applyOTP(otpauth, overwrite: true)
        }
    }

    private func save(keyID: String? = nil) async {
        if let error = model.validate() {
            await prompts.present(.error(error.message, title: "CannotSave".localize()))
            return
        }
        if !model.isEditing, !PGPAgent.shared.isPrepared {
            await prompts.present(.error("PgpKeyNotSet.".localize(), title: "CannotAddPassword".localize()))
            return
        }
        isSaving = true
        defer { isSaving = false }
        toasts.show("Saving".localize())
        do {
            let saved = try await model.save(keyID: keyID)
            toasts.success(model.isEditing ? "Success".localize() : "Done".localize())
            onSaved(saved)
            dismiss()
        } catch let error as EditorValidationError {
            toasts.dismiss()
            await prompts.present(.error(error.message, title: "CannotSave".localize()))
        } catch {
            toasts.dismiss()
            await handleSaveFailure(error)
        }
    }

    private func handleSaveFailure(_ error: Error) async {
        let title = model.isEditing ? "Cannot Edit Password" : "CannotAddPassword".localize()
        let result = await prompts.presentFailure(error, title: title)
        if result == .selectKey {
            keyRequest = KeyChoiceRequest.make(onPick: { keyID in
                Task { await save(keyID: keyID) }
            }, onCancel: {})
        }
    }

    private func delete() async {
        let answer = await prompts.present(.confirm(title: "DeletePassword?".localize(), confirmTitle: "Delete".localize(), destructive: true))
        guard answer == .confirmed else {
            return
        }
        do {
            try model.delete()
            dismiss()
            onDeleted()
        } catch {
            await prompts.present(.error(error.localizedDescription))
        }
    }
}

#Preview("PasswordEditorView") {
    PasswordEditorView(mode: .add, folder: "work")
}
