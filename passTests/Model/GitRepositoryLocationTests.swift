import XCTest

@testable import passKit
@testable import Pass

final class GitRepositoryLocationTests: XCTestCase {
    func testHttpsURL() {
        let location = GitRepositoryLocation(string: "https://github.com/user/repo.git")
        XCTAssertEqual(location.host, "github.com")
        XCTAssertEqual(location.path, "/user/repo.git")
    }

    func testSSHSchemeWithPort() {
        let location = GitRepositoryLocation(string: "ssh://git@example.org:2222/repo.git")
        XCTAssertEqual(location.host, "example.org")
        XCTAssertEqual(location.path, "/repo.git")
    }

    func testScpLikeURL() {
        let location = GitRepositoryLocation(string: "git@github.com:user/repo.git")
        XCTAssertEqual(location.host, "github.com")
        XCTAssertEqual(location.path, "/user/repo.git")
    }

    func testPlaceholderHasNoHost() {
        XCTAssertEqual(GitRepositoryLocation(string: "https://").host, "")
    }

    func testAuthenticationText() {
        XCTAssertEqual(GitRepositoryLocation.authenticationText(method: .password, username: "git", hasSSHKey: false), "git")
        XCTAssertEqual(GitRepositoryLocation.authenticationText(method: .key, username: "git", hasSSHKey: true), "SSHKey".localize())
    }
}
