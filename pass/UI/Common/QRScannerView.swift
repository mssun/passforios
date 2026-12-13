import OneTimePassword
import passKit
import SwiftUI

/// The legacy controller outlets its status label from the storyboard, so the view hierarchy is rebuilt here.
private final class HostedQRScannerController: QRScannerController {
    override func loadView() {
        let root = UIView()
        root.backgroundColor = .black
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.textAlignment = .center
        label.numberOfLines = 2
        label.backgroundColor = UIColor.white.withAlphaComponent(0.5)
        label.textColor = .black
        label.clipsToBounds = true
        root.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: root.safeAreaLayoutGuide.bottomAnchor, constant: -80),
            label.widthAnchor.constraint(greaterThanOrEqualToConstant: 300),
            label.heightAnchor.constraint(equalToConstant: 45),
        ])
        scannerOutput = label
        view = root
    }

    // The preview layer is sized in viewDidLoad, before this view has its final bounds.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        videoPreviewLayer?.frame = view.bounds
    }
}

private struct QRScannerRepresentable: UIViewControllerRepresentable {
    let validate: ((String) -> (accepted: Bool, message: String))?
    let onScan: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(validate: validate, onScan: onScan)
    }

    func makeUIViewController(context: Context) -> QRScannerController {
        let controller = HostedQRScannerController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_: QRScannerController, context: Context) {
        context.coordinator.validate = validate
        context.coordinator.onScan = onScan
    }

    static func dismantleUIViewController(_ controller: QRScannerController, coordinator _: Coordinator) {
        controller.captureSession?.stopRunning()
    }

    final class Coordinator: QRScannerControllerDelegate {
        var validate: ((String) -> (accepted: Bool, message: String))?
        var onScan: (String) -> Void

        init(validate: ((String) -> (accepted: Bool, message: String))?, onScan: @escaping (String) -> Void) {
            self.validate = validate
            self.onScan = onScan
        }

        func checkScannedOutput(line: String) -> (accepted: Bool, message: String) {
            validate?(line) ?? (true, line)
        }

        func handleScannedOutput(line: String) {
            onScan(line)
        }
    }
}

/// Camera preview that reports the first accepted QR code. Without `validate` every code is accepted.
struct QRScannerView: View {
    var validate: ((String) -> (accepted: Bool, message: String))?
    let onScan: (String) -> Void
    let onCancel: () -> Void

    var body: some View {
        QRScannerRepresentable(validate: validate, onScan: onScan)
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                        .glassCircle(interactive: true)
                }
                .buttonStyle(.plain)
                .padding()
                .accessibilityLabel("Cancel".localize())
            }
    }
}

/// Scanner for `otpauth://` codes, as used by the password editor.
struct OTPScanView: View {
    let onScan: (String) -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            QRScannerView(validate: Self.validate, onScan: onScan, onCancel: onCancel)
                .navigationTitle("Scan QR Code")
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    static func validate(_ line: String) -> (accepted: Bool, message: String) {
        if let url = URL(string: line), Token(url: url) != nil {
            return (true, "ValidTokenUrl".localize())
        }
        return (false, "InvalidTokenUrl".localize())
    }
}
