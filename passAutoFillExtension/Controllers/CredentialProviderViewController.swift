//
//  CredentialProviderViewController.swift
//  passAutoFillExtension
//
//  Created by Yishi Lin on 2018/9/24.
//  Copyright © 2018 Bob Sun. All rights reserved.
//

import AuthenticationServices
import LocalAuthentication
import passKit

class CredentialProviderViewController: ASCredentialProviderViewController {
    private lazy var passcodelock: PasscodeExtensionDisplay = { [unowned self] in
        PasscodeExtensionDisplay(extensionContext: extensionContext)
    }()

    private lazy var passwordsViewController: PasswordsViewController = (children.first as! UINavigationController).viewControllers.first as! PasswordsViewController

    private lazy var credentialProvider: CredentialProvider = { [unowned self] in
        CredentialProvider(viewController: self, extensionContext: extensionContext, afterDecryption: NotificationCenterDispatcher.showOTPNotification)
    }()

    private lazy var passwordsTableEntries = PasswordStore.shared.fetchPasswordEntityCoreData(withDir: false)
        .filter { !$0.path.hasPrefix("\(PasskeyStore.directoryName)/") }
        .map(PasswordTableEntry.init)

    private let passkeyStore = PasskeyStore()

    override func viewDidLoad() {
        super.viewDidLoad()
        passwordsViewController.dataSource = PasswordsTableDataSource(entries: passwordsTableEntries)
        passwordsViewController.selectionDelegate = self
        passwordsViewController.navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel,
            target: self,
            action: #selector(cancel)
        )
    }

    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        passcodelock.presentPasscodeLockIfNeeded(self) {
            self.view.isHidden = true
        } after: { [unowned self] in
            view.isHidden = false
            credentialProvider.identifier = serviceIdentifiers.first
            let url = serviceIdentifiers.first
                .map(\.identifier)
                .flatMap(URL.init)
            passwordsViewController.navigationItem.prompt = url?.host
            passwordsViewController.showPasswordsWithSuggestion(matching: url?.host ?? "")
        }
    }

    @available(iOS 17.0, *)
    override func prepareCredentialList(
        for _: [ASCredentialServiceIdentifier],
        requestParameters: ASPasskeyCredentialRequestParameters
    ) {
        passcodelock.presentPasscodeLockIfNeeded(self) { [weak self] in
            self?.view.isHidden = true
        } after: { [weak self] in
            guard let self else {
                return
            }
            view.isHidden = false
            loadPasskeys(
                relyingPartyID: requestParameters.relyingPartyIdentifier,
                allowedCredentialIDs: requestParameters.allowedCredentials,
                clientDataHash: requestParameters.clientDataHash,
                userVerificationPreference: requestParameters.userVerificationPreference
            )
        }
    }

    override func provideCredentialWithoutUserInteraction(for credentialIdentity: ASPasswordCredentialIdentity) {
        credentialProvider.identifier = credentialIdentity.serviceIdentifier
        if !PasscodeLock.shared.hasPasscode, Defaults.isRememberPGPPassphraseOn {
            credentialProvider.credentials(for: credentialIdentity)
        } else {
            cancelRequest(with: ASExtensionError.userInteractionRequired)
        }
    }

    override func prepareInterfaceToProvideCredential(for credentialIdentity: ASPasswordCredentialIdentity) {
        passcodelock.presentPasscodeLockIfNeeded(self) {
            self.view.isHidden = true
        } after: { [unowned self] in
            credentialProvider.credentials(for: credentialIdentity)
        }
    }

    @available(iOS 17.0, *)
    override func prepareInterface(forPasskeyRegistration registrationRequest: ASCredentialRequest) {
        guard let request = registrationRequest as? ASPasskeyCredentialRequest,
              let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity,
              request.supportedAlgorithms.isEmpty || request.supportedAlgorithms.contains(.ES256) else {
            cancelRequest(with: ASExtensionError.failed)
            return
        }

        passcodelock.presentPasscodeLockIfNeeded(self) { [weak self] in
            self?.view.isHidden = true
        } after: { [weak self] in
            guard let self else {
                return
            }
            view.isHidden = false
            confirmPasskeyRegistration(request: request, identity: identity)
        }
    }

    @available(iOS 17.0, *)
    override func prepareInterfaceToProvideCredential(for credentialRequest: ASCredentialRequest) {
        if let request = credentialRequest as? ASPasskeyCredentialRequest,
           let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity {
            passcodelock.presentPasscodeLockIfNeeded(self) { [weak self] in
                self?.view.isHidden = true
            } after: { [weak self] in
                guard let self else {
                    return
                }
                view.isHidden = false
                confirmPasskeyUse(request: request, identity: identity)
            }
            return
        }

        if let request = credentialRequest as? ASPasswordCredentialRequest,
           let identity = request.credentialIdentity as? ASPasswordCredentialIdentity {
            credentialProvider.identifier = identity.serviceIdentifier
            passcodelock.presentPasscodeLockIfNeeded(self) { [weak self] in
                self?.view.isHidden = true
            } after: { [weak self] in
                guard let self else {
                    return
                }
                view.isHidden = false
                credentialProvider.credentials(for: identity)
            }
            return
        }

        cancelRequest(with: ASExtensionError.credentialIdentityNotFound)
    }

    @available(iOS 17.0, *)
    override func provideCredentialWithoutUserInteraction(for credentialRequest: ASCredentialRequest) {
        if let request = credentialRequest as? ASPasskeyCredentialRequest,
           let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity {
            guard !PasscodeLock.shared.hasPasscode,
                  Defaults.isRememberPGPPassphraseOn,
                  request.userVerificationPreference != .required else {
                cancelRequest(with: ASExtensionError.userInteractionRequired)
                return
            }
            do {
                let credential = try passkeyStore.credential(
                    withID: identity.credentialID,
                    relyingPartyID: identity.relyingPartyIdentifier,
                    recordIdentifier: identity.recordIdentifier,
                    requestPGPKeyPassphrase: rememberedPassphrase
                )
                completeAssertion(
                    credential,
                    clientDataHash: request.clientDataHash,
                    userVerificationPreference: request.userVerificationPreference
                )
            } catch {
                cancelRequest(with: ASExtensionError.userInteractionRequired)
            }
            return
        }

        if let request = credentialRequest as? ASPasswordCredentialRequest,
           let identity = request.credentialIdentity as? ASPasswordCredentialIdentity {
            credentialProvider.identifier = identity.serviceIdentifier
            if !PasscodeLock.shared.hasPasscode, Defaults.isRememberPGPPassphraseOn {
                credentialProvider.credentials(for: identity)
            } else {
                cancelRequest(with: ASExtensionError.userInteractionRequired)
            }
            return
        }

        cancelRequest(with: ASExtensionError.credentialIdentityNotFound)
    }

    @objc
    private func cancel(_: AnyObject?) {
        extensionContext.cancelRequest(withError: NSError(domain: "PassExtension", code: 0))
    }

    @available(iOS 17.0, *)
    private func confirmPasskeyRegistration(request: ASPasskeyCredentialRequest, identity: ASPasskeyCredentialIdentity) {
        let alert = UIAlertController(
            title: "AddPasskey".localize(),
            message: "CreatePasskeyForAccount(%@,%@)".localize(identity.relyingPartyIdentifier, identity.userName),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel".localize(), style: .cancel) { [weak self] _ in
            self?.cancelRequest(with: ASExtensionError.userCanceled)
        })
        alert.addAction(UIAlertAction(title: "AddPasskey".localize(), style: .default) { [weak self] _ in
            self?.registerPasskey(request: request, identity: identity)
        })
        present(alert, animated: true)
    }

    @available(iOS 17.0, *)
    private func registerPasskey(request: ASPasskeyCredentialRequest, identity: ASPasskeyCredentialIdentity) {
        let userHandle: Data
        if identity.userHandle.isEmpty {
            var generator = SystemRandomNumberGenerator()
            userHandle = Data((0 ..< 32).map { _ in UInt8.random(in: 0 ... 255, using: &generator) })
        } else {
            userHandle = identity.userHandle
        }

        guard request.userVerificationPreference == .required else {
            createAndSavePasskey(request: request, identity: identity, userHandle: userHandle, userVerified: false)
            return
        }

        let context = LAContext()
        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "AuthenticateToCreatePasskey(%@)".localize(identity.relyingPartyIdentifier)
        ) { [weak self] success, _ in
            DispatchQueue.main.async {
                guard let self, success else {
                    self?.cancelRequest(with: ASExtensionError.userCanceled)
                    return
                }
                self.createAndSavePasskey(request: request, identity: identity, userHandle: userHandle, userVerified: true)
            }
        }
    }

    @available(iOS 17.0, *)
    private func createAndSavePasskey(
        request: ASPasskeyCredentialRequest,
        identity: ASPasskeyCredentialIdentity,
        userHandle: Data,
        userVerified: Bool
    ) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else {
                return
            }
            do {
                let registration = try PasskeyAuthenticator.createCredential(
                    relyingPartyID: identity.relyingPartyIdentifier,
                    userName: identity.userName,
                    userDisplayName: identity.userName,
                    userHandle: userHandle,
                    userVerified: userVerified
                )
                let path = try passkeyStore.save(
                    registration.credential,
                    requestPGPKeyPassphrase: Utils.createRequestPGPKeyPassphraseHandler(controller: self)
                )
                let credentialIdentity = ASPasskeyCredentialIdentity(
                    relyingPartyIdentifier: registration.credential.relyingPartyID,
                    userName: registration.credential.userName,
                    credentialID: registration.credential.credentialID,
                    userHandle: registration.credential.userHandle,
                    recordIdentifier: path
                )
                let credential = ASPasskeyRegistrationCredential(
                    relyingParty: registration.credential.relyingPartyID,
                    clientDataHash: request.clientDataHash,
                    credentialID: registration.credential.credentialID,
                    attestationObject: registration.attestationObject
                )
                ASCredentialIdentityStore.shared.saveCredentialIdentities([credentialIdentity]) { _, _ in
                    DispatchQueue.main.async {
                        self.extensionContext.completeRegistrationRequest(using: credential, completionHandler: nil)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.cancelRequest(with: ASExtensionError.failed)
                }
            }
        }
    }

    @available(iOS 17.0, *)
    private func confirmPasskeyUse(request: ASPasskeyCredentialRequest, identity: ASPasskeyCredentialIdentity) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else {
                return
            }
            do {
                let credential = try passkeyStore.credential(
                    withID: identity.credentialID,
                    relyingPartyID: identity.relyingPartyIdentifier,
                    recordIdentifier: identity.recordIdentifier,
                    requestPGPKeyPassphrase: Utils.createRequestPGPKeyPassphraseHandler(controller: self)
                )
                DispatchQueue.main.async {
                    self.confirmPasskeyUse(credential, request: request)
                }
            } catch {
                DispatchQueue.main.async {
                    self.cancelRequest(with: ASExtensionError.credentialIdentityNotFound)
                }
            }
        }
    }

    @available(iOS 17.0, *)
    private func loadPasskeys(
        relyingPartyID: String,
        allowedCredentialIDs: [Data],
        clientDataHash: Data,
        userVerificationPreference: ASAuthorizationPublicKeyCredentialUserVerificationPreference
    ) {
        do {
            let candidates = try passkeyStore.candidates(for: relyingPartyID)
            presentPasskeyPicker(
                candidates,
                relyingPartyID: relyingPartyID,
                allowedCredentialIDs: allowedCredentialIDs,
                clientDataHash: clientDataHash,
                userVerificationPreference: userVerificationPreference
            )
        } catch {
            cancelRequest(with: ASExtensionError.failed)
        }
    }

    @available(iOS 17.0, *)
    private func presentPasskeyPicker(
        _ candidates: [PasskeyCandidate],
        relyingPartyID: String,
        allowedCredentialIDs: [Data],
        clientDataHash: Data,
        userVerificationPreference: ASAuthorizationPublicKeyCredentialUserVerificationPreference
    ) {
        guard !candidates.isEmpty else {
            cancelRequest(with: ASExtensionError.credentialIdentityNotFound)
            return
        }
        let alert = UIAlertController(
            title: "ChoosePasskey".localize(),
            message: relyingPartyID,
            preferredStyle: .actionSheet
        )
        for candidate in candidates {
            alert.addAction(UIAlertAction(title: candidate.accountName, style: .default) { [weak self] _ in
                self?.loadSelectedPasskey(
                    candidate,
                    relyingPartyID: relyingPartyID,
                    allowedCredentialIDs: allowedCredentialIDs,
                    clientDataHash: clientDataHash,
                    userVerificationPreference: userVerificationPreference
                )
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel".localize(), style: .cancel) { [weak self] _ in
            self?.cancelRequest(with: ASExtensionError.userCanceled)
        })
        if let popover = alert.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        }
        present(alert, animated: true)
    }

    @available(iOS 17.0, *)
    private func loadSelectedPasskey(
        _ candidate: PasskeyCandidate,
        relyingPartyID: String,
        allowedCredentialIDs: [Data],
        clientDataHash: Data,
        userVerificationPreference: ASAuthorizationPublicKeyCredentialUserVerificationPreference
    ) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else {
                return
            }
            do {
                let matchingCredentials = try matchingCredentials(
                    in: candidate,
                    relyingPartyID: relyingPartyID,
                    allowedCredentialIDs: allowedCredentialIDs
                )
                guard !matchingCredentials.isEmpty else {
                    DispatchQueue.main.async {
                        self.cancelRequest(with: ASExtensionError.credentialIdentityNotFound)
                    }
                    return
                }

                saveCredentialIdentities(matchingCredentials, recordIdentifier: candidate.recordIdentifier)

                DispatchQueue.main.async {
                    self.presentCredentialPicker(
                        matchingCredentials,
                        relyingPartyID: relyingPartyID,
                        clientDataHash: clientDataHash,
                        userVerificationPreference: userVerificationPreference
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self.cancelRequest(with: ASExtensionError.failed)
                }
            }
        }
    }

    @available(iOS 17.0, *)
    private func matchingCredentials(
        in candidate: PasskeyCandidate,
        relyingPartyID: String,
        allowedCredentialIDs: [Data]
    ) throws -> [PasskeyCredential] {
        let credentials = try passkeyStore.credentials(
            inEntryWithPath: candidate.recordIdentifier,
            relyingPartyID: relyingPartyID,
            requestPGPKeyPassphrase: Utils.createRequestPGPKeyPassphraseHandler(controller: self)
        )
        guard !allowedCredentialIDs.isEmpty else {
            return credentials
        }
        return credentials.filter { allowedCredentialIDs.contains($0.credentialID) }
    }

    @available(iOS 17.0, *)
    private func saveCredentialIdentities(_ credentials: [PasskeyCredential], recordIdentifier: String) {
        let identities = credentials.map { credential in
            ASPasskeyCredentialIdentity(
                relyingPartyIdentifier: credential.relyingPartyID,
                userName: credential.userName,
                credentialID: credential.credentialID,
                userHandle: credential.userHandle,
                recordIdentifier: recordIdentifier
            )
        }
        ASCredentialIdentityStore.shared.saveCredentialIdentities(identities) { _, _ in }
    }

    @available(iOS 17.0, *)
    private func presentCredentialPicker(
        _ credentials: [PasskeyCredential],
        relyingPartyID: String,
        clientDataHash: Data,
        userVerificationPreference: ASAuthorizationPublicKeyCredentialUserVerificationPreference
    ) {
        guard !credentials.isEmpty else {
            cancelRequest(with: ASExtensionError.credentialIdentityNotFound)
            return
        }
        let alert = UIAlertController(
            title: "ChoosePasskey".localize(),
            message: relyingPartyID,
            preferredStyle: .actionSheet
        )
        for credential in credentials {
            let title = credential.userDisplayName.isEmpty ? credential.userName : credential.userDisplayName
            alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.confirmPasskeyUse(credential, clientDataHash: clientDataHash, userVerificationPreference: userVerificationPreference)
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel".localize(), style: .cancel) { [weak self] _ in
            self?.cancelRequest(with: ASExtensionError.userCanceled)
        })
        if let popover = alert.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        }
        present(alert, animated: true)
    }

    @available(iOS 17.0, *)
    private func confirmPasskeyUse(_ credential: PasskeyCredential, request: ASPasskeyCredentialRequest) {
        confirmPasskeyUse(
            credential,
            clientDataHash: request.clientDataHash,
            userVerificationPreference: request.userVerificationPreference
        )
    }

    @available(iOS 17.0, *)
    private func confirmPasskeyUse(
        _ credential: PasskeyCredential,
        clientDataHash: Data,
        userVerificationPreference: ASAuthorizationPublicKeyCredentialUserVerificationPreference
    ) {
        let title = credential.userDisplayName.isEmpty ? credential.userName : credential.userDisplayName
        let alert = UIAlertController(
            title: "UsePasskey".localize(),
            message: "UsePasskeyForAccount(%@,%@)".localize(title, credential.relyingPartyID),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel".localize(), style: .cancel) { [weak self] _ in
            self?.cancelRequest(with: ASExtensionError.userCanceled)
        })
        alert.addAction(UIAlertAction(title: "Continue".localize(), style: .default) { [weak self] _ in
            self?.completeAssertion(
                credential,
                clientDataHash: clientDataHash,
                userVerificationPreference: userVerificationPreference
            )
        })
        present(alert, animated: true)
    }

    @available(iOS 17.0, *)
    private func completeAssertion(
        _ credential: PasskeyCredential,
        clientDataHash: Data,
        userVerificationPreference: ASAuthorizationPublicKeyCredentialUserVerificationPreference
    ) {
        let verifyUser = userVerificationPreference == .required
        if verifyUser {
            let context = LAContext()
            context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "AuthenticateToUsePasskey(%@)".localize(credential.relyingPartyID)
            ) { [weak self] success, _ in
                DispatchQueue.main.async {
                    guard let self, success else {
                        self?.cancelRequest(with: ASExtensionError.userCanceled)
                        return
                    }
                    self.finishAssertion(credential, clientDataHash: clientDataHash, userVerified: true)
                }
            }
        } else {
            finishAssertion(credential, clientDataHash: clientDataHash, userVerified: false)
        }
    }

    @available(iOS 17.0, *)
    private func finishAssertion(_ credential: PasskeyCredential, clientDataHash: Data, userVerified: Bool) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else {
                return
            }
            do {
                let signingCredential = try passkeyStore.advanceSignatureCounter(
                    for: credential,
                    requestPGPKeyPassphrase: Utils.createRequestPGPKeyPassphraseHandler(controller: self)
                )
                let response = try PasskeyAuthenticator.makeAssertion(
                    for: signingCredential,
                    clientDataHash: clientDataHash,
                    userVerified: userVerified
                )
                let assertion = ASPasskeyAssertionCredential(
                    userHandle: signingCredential.userHandle,
                    relyingParty: signingCredential.relyingPartyID,
                    signature: response.signature,
                    clientDataHash: clientDataHash,
                    authenticatorData: response.authenticatorData,
                    credentialID: signingCredential.credentialID
                )
                DispatchQueue.main.async {
                    self.extensionContext.completeAssertionRequest(using: assertion, completionHandler: nil)
                }
            } catch {
                DispatchQueue.main.async {
                    self.cancelRequest(with: ASExtensionError.failed)
                }
            }
        }
    }

    private var rememberedPassphrase: (String) -> String {
        { keyID in
            AppKeychain.shared.get(for: AppKeychain.getPGPKeyPassphraseKey(keyID: keyID)) ?? ""
        }
    }

    private func cancelRequest(with error: ASExtensionError.Code) {
        extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code: error.rawValue))
    }
}

extension CredentialProviderViewController: PasswordSelectionDelegate {
    func selected(password: PasswordTableEntry) {
        credentialProvider.persistAndProvideCredentials(with: password.passwordEntity.path)
    }
}
