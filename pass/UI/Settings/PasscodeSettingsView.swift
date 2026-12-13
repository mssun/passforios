import passKit
import SwiftUI

@MainActor
struct PasscodeSettingsView: View {
    @State private var hasPasscode = PasscodeLock.shared.hasPasscode
    @State private var isSettingPasscode = false

    var body: some View {
        List {
            Section {
                LabeledContent("PasscodeLock".localize(), value: hasPasscode ? "On".localize() : "Off".localize())
            }

            Section {
                if hasPasscode {
                    Button("ChangePasscode".localize()) {
                        isSettingPasscode = true
                    }
                    Button("RemovePasscode".localize(), role: .destructive) {
                        PasscodeVerification.present {
                            PasscodeLock.shared.delete()
                            refresh()
                        }
                    }
                } else {
                    Button("SetPasscode".localize()) {
                        isSettingPasscode = true
                    }
                }
            }
        }
        .navigationTitle("PasscodeLock".localize())
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isSettingPasscode, onDismiss: refresh) {
            SetPasscodeSheet()
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        hasPasscode = PasscodeLock.shared.hasPasscode
        SettingsModel.shared.refresh()
    }
}

private struct SetPasscodeSheet: View {
    @State private var passcode = ""
    @State private var confirmation = ""
    @Environment(\.dismiss) private var dismiss

    // Same rule as the old alert: both fields equal and at least 4 characters.
    private var isValid: Bool {
        passcode == confirmation && passcode.count >= 4
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Passcode".localize(), text: $passcode)
                    SecureField("PasswordConfirmation".localize(), text: $confirmation)
                } header: {
                    Text("FillInAppPasscode.".localize())
                        .textCase(nil)
                } footer: {
                    if !confirmation.isEmpty, passcode != confirmation {
                        Text("PasscodesDoNotMatch".localize())
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("SetPasscode".localize())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel".localize()) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save".localize()) {
                        PasscodeLock.shared.save(passcode: passcode)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// Removing the passcode first asks for the current one, using the same UIKit screen as the lock itself.
@MainActor
enum PasscodeVerification {
    static func present(onSuccess: @escaping () -> Void) {
        let controller = PasscodeLockViewController()
        controller.successCallback = onSuccess
        topViewController()?.present(controller, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first { $0.activationState == .foregroundActive }?.windows.first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
