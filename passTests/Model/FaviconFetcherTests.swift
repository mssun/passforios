import XCTest

@testable import Pass

final class FaviconFetcherTests: XCTestCase {
    func testNormalizedPrefersHttps() {
        XCTAssertEqual(FaviconURL.normalized("http://example.com"), "https://example.com")
        XCTAssertEqual(FaviconURL.normalized("HTTP://example.com/a"), "https://example.com/a")
        XCTAssertEqual(FaviconURL.normalized("https://example.com"), "https://example.com")
        XCTAssertEqual(FaviconURL.normalized("example.com"), "https://example.com")
    }

    func testDomainGuessAcceptsDomainLikeNames() {
        XCTAssertEqual(FaviconURL.domainGuess(fromName: "github.com"), "github.com")
        XCTAssertEqual(FaviconURL.domainGuess(fromName: "mail.example.co.uk"), "mail.example.co.uk")
    }

    func testDomainGuessRejectsOtherNames() {
        XCTAssertNil(FaviconURL.domainGuess(fromName: "github"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: "my bank.com"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: "work/github.com"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: ".com"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: "example."))
        XCTAssertNil(FaviconURL.domainGuess(fromName: "a..com"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: "192.168.0.1"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: "v1.2"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: " github.com"))
    }

    func testDomainGuessRejectsUsernamesAndEmails() {
        XCTAssertNil(FaviconURL.domainGuess(fromName: "alice@mail.example"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: "bob.shop@mail.example"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: "user_name.com"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: "-bad.com"))
        XCTAssertNil(FaviconURL.domainGuess(fromName: "bad-.com"))
    }

    func testFolderGuessPrefersOutermostHostname() {
        XCTAssertEqual(FaviconURL.domainGuess(fromFolders: ["shop.example.com"]), "shop.example.com")
        XCTAssertNil(FaviconURL.domainGuess(fromFolders: ["Work", "production"]))
        XCTAssertEqual(FaviconURL.domainGuess(fromFolders: ["Work", "login.example.com"]), "login.example.com")
        XCTAssertEqual(FaviconURL.domainGuess(fromFolders: ["example.org", "work", "mail.example.org"]), "example.org")
        XCTAssertEqual(FaviconURL.domainGuess(fromFolders: ["example.org", "work"]), "example.org")
        XCTAssertNil(FaviconURL.domainGuess(fromFolders: []))
    }

    func testCheapGuessUsesFolderBeforeName() {
        XCTAssertEqual(FaviconURL.cheapGuess(name: "alice@mail.example", folders: ["shop.example.com"]), "shop.example.com")
        XCTAssertEqual(FaviconURL.cheapGuess(name: "bob.shop@mail.example", folders: ["login.example.org"]), "login.example.org")
        XCTAssertEqual(FaviconURL.cheapGuess(name: "github.com", folders: ["work"]), "github.com")
        XCTAssertNil(FaviconURL.cheapGuess(name: "me@example.com", folders: ["Work", "production"]))
    }

    func testProgressCounting() {
        var progress = FaviconProgress(total: 4)
        XCTAssertEqual(progress.fraction, 0)
        progress.record(.fetched)
        progress.record(.failed)
        progress.record(.skipped)
        XCTAssertEqual(progress.processed, 3)
        XCTAssertEqual(progress.fetched, 1)
        XCTAssertEqual(progress.failed, 1)
        XCTAssertEqual(progress.skipped, 1)
        XCTAssertEqual(progress.fraction, 0.75, accuracy: 0.0001)
        XCTAssertEqual(FaviconProgress().fraction, 0)
    }

    private final class Gauge: @unchecked Sendable {
        private let lock = NSLock()
        private var current = 0
        private(set) var peak = 0

        func enter() {
            lock.lock()
            current += 1
            peak = max(peak, current)
            lock.unlock()
        }

        func leave() {
            lock.lock()
            current -= 1
            lock.unlock()
        }
    }

    @MainActor
    func testRunnerNeverExceedsLimitAndHandlesEverything() async {
        let gauge = Gauge()
        var inputs = Array(0 ..< 20)[...]
        var handled: [Int] = []
        await BoundedRunner.process(
            limit: 4,
            spacing: .zero,
            next: { inputs.popFirst() },
            work: { value in
                gauge.enter()
                try? await Task.sleep(for: .milliseconds(10))
                gauge.leave()
                return value
            },
            handle: { handled.append($0) }
        )
        XCTAssertEqual(handled.sorted(), Array(0 ..< 20))
        XCTAssertLessThanOrEqual(gauge.peak, 4)
        XCTAssertGreaterThan(gauge.peak, 1)
    }

    @MainActor
    func testRunnerStopsPullingWhenCancelled() async {
        var pulled = 0
        let task = Task { @MainActor in
            await BoundedRunner.process(
                limit: 2,
                spacing: .milliseconds(20),
                next: { pulled += 1; return pulled },
                work: { $0 },
                handle: { _ in }
            )
        }
        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()
        await task.value
        let atCancel = pulled
        try? await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(pulled, atCancel)
        XCTAssertLessThan(pulled, 50)
    }
}
