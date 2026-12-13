import XCTest

@testable import Pass

@MainActor
final class PromptCenterTests: XCTestCase {
    private var toasts: ToastCenter!
    private var prompts: PromptCenter!

    override func setUp() {
        super.setUp()
        toasts = ToastCenter()
        prompts = PromptCenter(toasts: toasts)
    }

    private func requestTextInBackground(_ result: @escaping @Sendable (String?) -> Void) {
        let prompts = prompts!
        DispatchQueue.global().async {
            result(prompts.requestText(title: "Password", message: "", initial: "", secure: true))
        }
    }

    private func waitForActivePrompt() async throws {
        for _ in 0 ..< 200 where prompts.active == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNotNil(prompts.active)
    }

    func testPassphrasePromptCancelReturnsNil() async throws {
        let finished = expectation(description: "requestText returned")
        let returned = LockedBox<String?>(nil)
        requestTextInBackground {
            returned.value = $0
            finished.fulfill()
        }

        try await waitForActivePrompt()
        prompts.cancelAll()

        await fulfillment(of: [finished], timeout: 2)
        XCTAssertNil(returned.value)
        XCTAssertNil(prompts.active)
    }

    func testPassphrasePromptOKReturnsText() async throws {
        let finished = expectation(description: "requestText returned")
        let returned = LockedBox<String?>(nil)
        requestTextInBackground {
            returned.value = $0
            finished.fulfill()
        }

        try await waitForActivePrompt()
        prompts.input = "secret"
        prompts.resolve(.text(prompts.input))

        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(returned.value, "secret")
    }

    func testToastSuccessAutoDismisses() async throws {
        toasts.success("Done")
        XCTAssertEqual(toasts.current?.kind, .success)

        try await Task.sleep(for: .milliseconds(1100))

        XCTAssertNil(toasts.current)
    }

    func testToastShownAfterSuccessIsNotDismissedByEarlierTimer() async throws {
        toasts.success("Done")
        toasts.show("Syncing")

        try await Task.sleep(for: .milliseconds(1100))

        XCTAssertEqual(toasts.current?.text, "Syncing")
    }

    func testRequestTextDismissesToast() async throws {
        toasts.show("Syncing")
        let finished = expectation(description: "requestText returned")
        requestTextInBackground { _ in finished.fulfill() }

        try await waitForActivePrompt()
        XCTAssertNil(toasts.current)

        prompts.cancelAll()
        await fulfillment(of: [finished], timeout: 2)
    }

    func testQueuedPromptsAreShownOneAtATime() async {
        async let first = prompts.present(.confirm(title: "First"))
        async let second = prompts.present(.confirm(title: "Second"))

        for _ in 0 ..< 100 where prompts.active == nil {
            await Task.yield()
        }
        let firstTitle = prompts.active?.title
        prompts.resolve(.confirmed)
        for _ in 0 ..< 100 where prompts.active == nil {
            await Task.yield()
        }
        let secondTitle = prompts.active?.title
        prompts.resolve(.cancelled)

        _ = await (first, second)
        XCTAssertEqual(Set([firstTitle, secondTitle].compactMap { $0 }), ["First", "Second"])
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) {
        stored = value
    }

    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
