import passKit
import UIKit

enum DetailError: Error, Equatable, LocalizedError {
    case notHOTP
    case noValidURL

    var errorDescription: String? {
        switch self {
        case .notHOTP:
            "GetNextPasswordOfNonHotp.".localize()
        case .noValidURL:
            "CannotFindValidUrl".localize()
        }
    }
}

struct OTPDisplay: Equatable {
    let type: OTPType
    let title: String
    let code: String
    let period: TimeInterval
}

@Observable @MainActor
final class PasswordDetailModel {
    enum LoadState {
        case loading
        case loaded
        case failed(Error)
    }

    let entry: PasswordTableEntry

    private(set) var password: Password?
    private(set) var state = LoadState.loading
    private(set) var lastUpdatedText = ""
    var passwordRevealed = false

    @ObservationIgnored private let passModel: PassModel
    @ObservationIgnored private let toasts: ToastCenter
    @ObservationIgnored private let metadata: PasswordMetadataCache

    init(entry: PasswordTableEntry, passModel: PassModel? = nil, toasts: ToastCenter? = nil, metadata: PasswordMetadataCache? = nil) {
        self.metadata = metadata ?? .shared
        self.entry = entry
        self.passModel = passModel ?? .shared
        self.toasts = toasts ?? .shared
    }

    var path: String {
        entry.passwordEntity.path
    }

    func load(keyID: String? = nil) async {
        state = .loading
        do {
            let decrypted = try await passModel.decrypt(path: path, keyID: keyID)
            setPassword(decrypted)
            metadata.record(path: path, password: decrypted)
            state = .loaded
            await loadLastUpdated()
        } catch {
            state = .failed(error)
        }
    }

    func setPassword(_ password: Password) {
        self.password = password
    }

    private func loadLastUpdated() async {
        let store = passModel.store
        let path = path
        let info = await Task.detached { store.getLatestUpdateInfo(path: path) }.value
        lastUpdatedText = "LastUpdated".localize(info)
    }

    // MARK: - Fields

    /// Username-like fields followed by the password itself, as the old "main" section listed them.
    var identityFields: [AdditionField] {
        guard let password else {
            return []
        }
        var fields = [AdditionField]()
        if let username = password.username {
            fields.append(Constants.USERNAME_KEYWORD => username)
        }
        if let user = password.user {
            fields.append(Constants.USER_KEYWORD => user)
        }
        if let login = password.login {
            fields.append(Constants.LOGIN_KEYWORD => login)
        }
        return fields
    }

    var additionFields: [AdditionField] {
        password?.getFilteredAdditions() ?? []
    }

    var hiddenFieldCount: Int {
        guard let password else {
            return 0
        }
        return (Defaults.isHideUnknownOn ? password.numberOfUnknowns : 0)
            + (Defaults.isHideOTPOn ? password.numberOfOtpRelated : 0)
    }

    var rawText: String {
        password?.plainText ?? ""
    }

    // MARK: - One-time passwords

    var otpType: OTPType {
        password?.otpType ?? .none
    }

    func otpDisplay() -> OTPDisplay? {
        guard let password, password.otpType != .none, let (_, code) = password.getOtpStrings() else {
            return nil
        }
        return OTPDisplay(
            type: password.otpType,
            title: password.otpType.rawValue.localize(),
            code: code,
            period: Self.otpPeriod(in: password.plainText)
        )
    }

    static func remainingSeconds(at date: Date, period: TimeInterval) -> Int {
        guard period > 0 else {
            return 0
        }
        return Int(period - date.timeIntervalSince1970.truncatingRemainder(dividingBy: period))
    }

    // Password does not expose its token period, so read it from the same fields its token is built from.
    static func otpPeriod(in plainText: String, default defaultPeriod: TimeInterval = 30) -> TimeInterval {
        for line in plainText.split(whereSeparator: \.isNewline) {
            let lowercased = line.lowercased()
            if lowercased.contains("otpauth"), let range = lowercased.range(of: "period="),
               let period = TimeInterval(lowercased[range.upperBound...].prefix { $0.isNumber }) {
                return period
            }
            if lowercased.hasPrefix("otp_period:"),
               let period = TimeInterval(lowercased.dropFirst("otp_period:".count).trimmingCharacters(in: .whitespaces)) {
                return period
            }
        }
        return defaultPeriod
    }

    func nextHOTP() async throws {
        guard let password, password.otpType == .hotp else {
            throw DetailError.notHOTP
        }
        if let code = password.getNextHotp() {
            SecurePasteboard.shared.copy(textToCopy: code)
        }
        guard password.changed != 0 else {
            return
        }
        do {
            try await passModel.edit(entry.passwordEntity, with: password)
            toasts.success("PasswordCopied".localize() | "CounterUpdated".localize())
        } catch {
            toasts.success(error.localizedDescription)
        }
    }

    // MARK: - Actions

    func copyPassword() {
        guard let password else {
            return
        }
        SecurePasteboard.shared.copy(textToCopy: password.password)
        toasts.success("PasswordCopiedToPasteboard.".localize())
    }

    func copyUsername() {
        guard let username = password?.username ?? password?.login ?? password?.user else {
            return
        }
        SecurePasteboard.shared.copy(textToCopy: username)
        toasts.success("UsernameCopiedToPasteboard.".localize())
    }

    func openAndCopy() throws {
        guard let address = password?.urlString, let url = URL(string: Self.webAddress(from: address)) else {
            throw DetailError.noValidURL
        }
        SecurePasteboard.shared.copy(textToCopy: password?.password)
        UIApplication.shared.open(url)
    }

    static func webAddress(from address: String) -> String {
        let lowercased = address.lowercased()
        if lowercased.hasPrefix("https://") || lowercased.hasPrefix("http://") {
            return address
        }
        return "https://\(address)"
    }
}
