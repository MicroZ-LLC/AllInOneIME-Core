import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct OlderGitTests {
    private final class OlderGit: GitRunning {
        static let first = String(repeating: "a", count: 40), second = String(repeating: "b", count: 40)
        let head = Locked(initialState: OlderGit.first)

        func run(_ arguments: [String], in directory: URL?) async throws -> GitResult {
            let command = arguments.dropFirst(ExtensionSources.noHooks.count)
            switch command.first {
            case "reset", "merge", "checkout":
                if command.contains("--end-of-options") {
                    return GitResult(status: 128, errors: "fatal: option '--end-of-options' must come before non-option arguments")
                }
                head.withLock { $0 = Self.second }
            case "rev-parse":
                return GitResult(status: 0, output: command.last == "HEAD" ? head.withLock { $0 } : Self.second)
            case "show": return GitResult(status: 0, output: head.withLock { $0 } + "\u{1F}2027-01-01T00:00:00Z")
            default: break
            }
            return GitResult(status: 0)
        }
    }

    private let source = ExtensionSource(url: "https://git.example.com/team/extensions")

    private func manager() -> ExtensionSourceManager {
        ExtensionSourceManager(root: TestScratch.temporary("older-git-\(UUID().uuidString)", isDirectory: true), git: OlderGit())
    }

    @Test func anOlderGitUpdatesASource() async throws {
        let status = try await manager().update(source, ExtensionSourceStatus(url: source.url, commit: OlderGit.first))
        #expect(status.commit == OlderGit.second)
    }

    @Test(arguments: ["v2", OlderGit.second])
    func anOlderGitPinsASource(_ pin: String) async throws {
        let status = try await manager().pin(source, to: pin, ExtensionSourceStatus(url: source.url, commit: OlderGit.first))
        #expect(status.commit == OlderGit.second)
    }
}
