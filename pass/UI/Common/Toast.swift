import SwiftUI

struct Toast: Equatable {
    enum Kind: Equatable {
        case busy
        case progress(Float)
        case success
        case error
    }

    let kind: Kind
    let text: String
}

/// Replacement for the SVProgressHUD calls: a blocking card shown over the whole app.
@Observable @MainActor
final class ToastCenter {
    static let shared = ToastCenter()

    static let successDuration: Duration = .seconds(1)

    private(set) var current: Toast?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    func show(_ text: String) {
        present(Toast(kind: .busy, text: text))
    }

    func progress(_ value: Float?, text: String) {
        if let value {
            present(Toast(kind: .progress(min(max(value, 0), 1)), text: text))
        } else {
            show(text)
        }
    }

    func success(_ text: String) {
        present(Toast(kind: .success, text: text))
        scheduleDismiss(after: Self.successDuration)
    }

    func error(_ text: String) {
        present(Toast(kind: .error, text: text))
        scheduleDismiss(after: Self.successDuration)
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        current = nil
    }

    private func present(_ toast: Toast) {
        dismissTask?.cancel()
        dismissTask = nil
        current = toast
    }

    private func scheduleDismiss(after duration: Duration) {
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else {
                return
            }
            self?.current = nil
            self?.dismissTask = nil
        }
    }
}

private struct ToastCard: View {
    let toast: Toast

    var body: some View {
        VStack(spacing: 12) {
            indicator
            Text(toast.text)
                .font(.subheadline)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(minWidth: 150, minHeight: 100)
        .glassCard()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var indicator: some View {
        switch toast.kind {
        case .busy:
            ProgressView()
        case let .progress(value):
            ProgressView(value: value)
                .frame(width: 120)
        case .success:
            Image(systemName: "checkmark.circle")
                .font(.largeTitle)
        case .error:
            Image(systemName: "xmark.circle")
                .font(.largeTitle)
        }
    }
}

private struct ToastHost: ViewModifier {
    let center: ToastCenter

    func body(content: Content) -> some View {
        content
            .overlay {
                if let toast = center.current {
                    ZStack {
                        // Full-screen layer that swallows touches, like SVProgressHUD's .black mask type.
                        Color.black.opacity(0.25)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                        ToastCard(toast: toast)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: center.current)
    }
}

extension View {
    func toastHost(_ center: ToastCenter? = nil) -> some View {
        modifier(ToastHost(center: center ?? .shared))
    }
}

#Preview("Toast") {
    let center = ToastCenter()
    return Text("Content")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toastHost(center)
        .task { center.progress(0.4, text: "Pulling") }
}
