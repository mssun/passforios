import passKit
import SwiftUI

struct Prompt: Identifiable {
    enum Kind {
        case text(initial: String, secure: Bool)
        case confirm(confirmTitle: String, destructive: Bool)
        case notice
        case error
        case missingKey
    }

    let id = UUID()
    let title: String
    let message: String
    let kind: Kind

    static func text(title: String, message: String, initial: String = "", secure: Bool = false) -> Prompt {
        Prompt(title: title, message: message, kind: .text(initial: initial, secure: secure))
    }

    static func confirm(title: String, message: String = "", confirmTitle: String = "Ok".localize(), destructive: Bool = false) -> Prompt {
        Prompt(title: title, message: message, kind: .confirm(confirmTitle: confirmTitle, destructive: destructive))
    }

    static func notice(title: String, message: String) -> Prompt {
        Prompt(title: title, message: message, kind: .notice)
    }

    static func error(_ message: String, title: String = "Error".localize()) -> Prompt {
        Prompt(title: title, message: message, kind: .error)
    }

    static func missingKey(title: String, message: String) -> Prompt {
        Prompt(title: title, message: message, kind: .missingKey)
    }
}

enum PromptResult: Equatable {
    case text(String)
    case confirmed
    case cancelled
    case selectKey
}

/// Single source of alerts for the SwiftUI layer. Prompts are queued and shown one at a time by `.promptHost()`.
@Observable @MainActor
final class PromptCenter {
    static let shared = PromptCenter()

    private(set) var active: Prompt?
    var input = ""

    @ObservationIgnored private var queue: [(prompt: Prompt, continuation: CheckedContinuation<PromptResult, Never>)] = []
    @ObservationIgnored private var continuation: CheckedContinuation<PromptResult, Never>?
    @ObservationIgnored private let toasts: ToastCenter

    init(toasts: ToastCenter? = nil) {
        self.toasts = toasts ?? .shared
    }

    @discardableResult
    func present(_ prompt: Prompt) async -> PromptResult {
        await withCheckedContinuation { continuation in
            queue.append((prompt, continuation))
            activateNextIfIdle()
        }
    }

    func resolve(_ result: PromptResult) {
        guard let continuation else {
            return
        }
        self.continuation = nil
        active = nil
        continuation.resume(returning: result)
        // Activating on the next turn lets the alert dismiss before a queued one is presented.
        Task { activateNextIfIdle() }
    }

    /// Resolves the visible prompt and everything queued behind it as cancelled, so blocked callers wake up.
    func cancelAll() {
        let pending = queue
        queue.removeAll()
        pending.forEach { $0.continuation.resume(returning: .cancelled) }
        resolve(.cancelled)
    }

    /// Blocks the calling thread until the user answers. Must not be called on the main thread.
    /// Returns nil when cancelled.
    nonisolated func requestText(title: String, message: String, initial: String, secure: Bool) -> String? {
        dispatchPrecondition(condition: .notOnQueue(.main))
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResultBox()
        Task { @MainActor in
            toasts.dismiss()
            let result = await present(.text(title: title, message: message, initial: initial, secure: secure))
            if case let .text(text) = result {
                box.text = text
            }
            semaphore.signal()
        }
        semaphore.wait()
        return box.text
    }

    private func activateNextIfIdle() {
        guard active == nil, !queue.isEmpty else {
            return
        }
        let next = queue.removeFirst()
        if case let .text(initial, _) = next.prompt.kind {
            input = initial
        }
        continuation = next.continuation
        active = next.prompt
    }
}

private final class ResultBox: @unchecked Sendable {
    var text: String?
}

private struct PromptHost: ViewModifier {
    let center: PromptCenter

    func body(content: Content) -> some View {
        @Bindable var center = center
        content
            .alert(
                center.active?.title ?? "",
                // Every button resolves explicitly, so the system dismissing the alert needs no handling.
                isPresented: Binding(get: { center.active != nil }, set: { _ in }),
                presenting: center.active
            ) { prompt in
                actions(for: prompt, input: $center.input)
            } message: { prompt in
                if !prompt.message.isEmpty {
                    Text(prompt.message)
                }
            }
    }

    @ViewBuilder
    private func actions(for prompt: Prompt, input: Binding<String>) -> some View {
        switch prompt.kind {
        case let .text(_, secure):
            if secure {
                SecureField("", text: input)
            } else {
                TextField("", text: input)
            }
            Button("Ok".localize()) { center.resolve(.text(input.wrappedValue)) }
            Button("Cancel".localize(), role: .cancel) { center.resolve(.cancelled) }
        case let .confirm(confirmTitle, destructive):
            Button(confirmTitle, role: destructive ? .destructive : nil) { center.resolve(.confirmed) }
            Button("Cancel".localize(), role: .cancel) { center.resolve(.cancelled) }
        case .notice, .error:
            Button("Ok".localize()) { center.resolve(.confirmed) }
        case .missingKey:
            Button("Select Key") { center.resolve(.selectKey) }
            Button("Cancel".localize(), role: .cancel) { center.resolve(.cancelled) }
        }
    }
}

extension View {
    func promptHost(_ center: PromptCenter? = nil) -> some View {
        modifier(PromptHost(center: center ?? .shared))
    }
}
