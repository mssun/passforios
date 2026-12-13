import passKit
import SwiftUI

@MainActor
struct PasswordDetailView: View {
    let entry: PasswordTableEntry

    @State private var model: PasswordDetailModel
    @State private var hotpRevealed = false
    @State private var hotpVersion = 0
    @State private var isEditing = false
    @State private var keyRequest: KeyChoiceRequest?

    @Environment(\.dismiss) private var dismiss

    private let passModel = PassModel.shared
    private let prompts = PromptCenter.shared

    init(entry: PasswordTableEntry) {
        self.entry = entry
        _model = State(initialValue: PasswordDetailModel(entry: entry))
    }

    /// Same title and subtitle the list shows, using whatever the metadata cache knows right now.
    private var rowDisplay: RowDisplay {
        RowDisplay.make(
            entityName: entry.passwordEntity.name,
            folders: entry.passwordEntity.getDirArray(),
            cached: PasswordMetadataCache.shared.metadata(for: entry.passwordEntity.path),
            layout: passModel.rowLayout
        )
    }

    var body: some View {
        // Reading the token makes the detail refresh when a display setting changes.
        let _ = passModel.detailDisplayToken
        let display = rowDisplay
        List {
            Section {
                DetailHero(
                    title: display.title,
                    path: model.path,
                    folder: display.subtitle,
                    isSynced: entry.isSynced,
                    urlString: model.password?.urlString,
                    hideImages: passModel.hideImages
                )
                .listRowBackground(Color.clear)
                if model.password != nil {
                    actionButtons
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .listRowSeparator(.hidden)
                }
            }
            if model.password != nil {
                fieldSections
            }
        }
        .navigationTitle(display.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { isEditing = true }
                    .disabled(model.password == nil)
            }
        }
        .overlay {
            if case .loading = model.state {
                ProgressView()
            }
        }
        .sheet(isPresented: $isEditing) {
            if case .edit = editorMode, let password = model.password {
                PasswordEditorView(mode: editorMode, password: password, onSaved: { saved in
                    didSave(saved)
                }, onDeleted: { dismiss() })
            }
        }
        .keyChoiceDialog($keyRequest)
        .task {
            guard model.password == nil else {
                return
            }
            await load()
        }
        .onChange(of: passModel.detailDiscardToken) {
            Task {
                await prompts.present(.notice(title: "Notice".localize(), message: "PreviousChangesDiscarded.".localize()))
                dismiss()
            }
        }
        // A Siri shortcut can change the store in the background, so check again when coming back.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task { await reloadAfterForeground() }
        }
    }

    private var editorMode: PasswordEditorModel.Mode {
        .edit(entry.passwordEntity)
    }

    // MARK: - Content

    private var actionButtons: some View {
        actionButtonRow
    }

    private var actionButtonRow: some View {
        HStack(spacing: 12) {
            actionButton("Password".localize(), systemImage: "key") {
                model.copyPassword()
            }
            actionButton("Username", systemImage: "person") {
                model.copyUsername()
            }
            .disabled(model.identityFields.isEmpty)
            actionButton("CopyAndOpen".localize(), systemImage: "safari") {
                openAndCopy()
            }
        }
    }

    private func actionButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.title3)
                Text(title)
                    .font(.caption2)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.vertical, 6)
        }
        .glassActionButtonStyle()
    }

    @ViewBuilder
    private var fieldSections: some View {
        Section {
            ForEach(model.identityFields, id: \.title) { field in
                plainField(field)
            }
            SecureRevealField(label: "Password".localize(), value: model.password?.password ?? "", revealed: $model.passwordRevealed)
                .contextMenu { copyButton(model.password?.password) }
        }
        if let otp = model.otpDisplay() {
            Section("OneTimePassword".localize()) {
                otpRow(otp)
            }
        }
        if !model.additionFields.isEmpty {
            Section("Additions".localize()) {
                ForEach(model.additionFields, id: \.title) { field in
                    additionRow(field)
                }
            }
        }
        Section {
            NavigationLink {
                RawPasswordView(name: entry.title, text: model.rawText)
            } label: {
                HStack {
                    Text("ShowRaw".localize())
                    Spacer()
                    if model.hiddenFieldCount > 0 {
                        Text("HiddenFields(%d)".localize(model.hiddenFieldCount))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } footer: {
            if !model.lastUpdatedText.isEmpty {
                Text(model.lastUpdatedText)
            }
        }
    }

    private func plainField(_ field: AdditionField) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(field.title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(field.content)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu { copyButton(field.content) }
    }

    @ViewBuilder
    private func additionRow(_ field: AdditionField) -> some View {
        if field.title.lowercased().contains("url") {
            plainField(field)
                .contextMenu {
                    copyButton(field.content)
                    Button("CopyAndOpen".localize(), systemImage: "safari") { openAndCopy() }
                }
        } else {
            plainField(field)
        }
    }

    @ViewBuilder
    private func otpRow(_ otp: OTPDisplay) -> some View {
        switch otp.type {
        case .hotp:
            // Reading the version re-renders the row once the counter has moved.
            let _ = hotpVersion
            HStack {
                SecureRevealField(label: otp.title, value: model.otpDisplay()?.code ?? otp.code, revealed: $hotpRevealed, colorize: false)
                Button("NextPassword".localize()) { nextHOTP() }
                    .buttonStyle(.bordered)
            }
            .contextMenu { copyButton(otp.code) }
        default:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let current = model.otpDisplay() ?? otp
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current.title)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(current.code)
                            .font(.system(.title3, design: .monospaced))
                    }
                    Spacer()
                    OTPRing(remaining: PasswordDetailModel.remainingSeconds(at: context.date, period: current.period), period: current.period)
                }
                .contentShape(Rectangle())
                .onTapGesture { SecurePasteboard.shared.copy(textToCopy: current.code) }
                .contextMenu { copyButton(current.code) }
            }
        }
    }

    private func copyButton(_ value: String?) -> some View {
        Button("CopyToPasteboard".localize(), systemImage: "doc.on.doc") {
            SecurePasteboard.shared.copy(textToCopy: value)
        }
    }

    // MARK: - Actions

    private func openAndCopy() {
        do {
            try model.openAndCopy()
        } catch {
            Task { await prompts.present(.error(error.localizedDescription)) }
        }
    }

    private func nextHOTP() {
        Task {
            do {
                try await model.nextHOTP()
                hotpVersion += 1
            } catch {
                await prompts.present(.error(error.localizedDescription))
            }
        }
    }

    private func didSave(_ saved: PasswordEntity?) {
        if let saved, saved.path == model.path, let password = model.password {
            model.setPassword(password)
            hotpVersion += 1
        } else {
            // The entry moved, so this screen no longer points at it.
            dismiss()
        }
    }

    // MARK: - Loading

    private func load(keyID: String? = nil) async {
        await model.load(keyID: keyID)
        if case let .failed(error) = model.state {
            await handle(failure: error)
        } else if Defaults.autoCopyOTP, let otp = model.otpDisplay(), otp.type == .totp {
            SecurePasteboard.shared.copy(textToCopy: otp.code)
        }
    }

    private func handle(failure error: Error) async {
        let title = "CannotShowPassword".localize()
        if case ModelError.cancelled = error {
            dismiss()
            return
        }
        if Defaults.isYubiKeyEnabled {
            await prompts.present(.error(error.localizedDescription, title: title))
            dismiss()
        } else if case ModelError.missingKey = error {
            let result = await prompts.presentFailure(error, title: title)
            if result == .selectKey {
                keyRequest = KeyChoiceRequest.make(onPick: { keyID in
                    Task { await load(keyID: keyID) }
                }, onCancel: { dismiss() })
            } else {
                dismiss()
            }
        } else {
            let result = await prompts.present(.confirm(title: title, message: error.localizedDescription, confirmTitle: "TryAgain".localize()))
            if result == .confirmed {
                await load()
            } else {
                dismiss()
            }
        }
    }

    private func reloadAfterForeground() async {
        guard passModel.folderExists(path: model.path) else {
            dismiss()
            return
        }
        await load()
    }
}
