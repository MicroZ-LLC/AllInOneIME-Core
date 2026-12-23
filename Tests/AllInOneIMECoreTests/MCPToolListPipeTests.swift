#if os(macOS) || os(Linux)
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

@Suite struct MCPToolListPipeTests {
    @Test func aServersOutputIsClosedOnceItsToolsAreListed() async throws {
        let answers = #"""
        read a; echo '{"id":1,"result":{}}'; read b; read c; echo '{"id":2,"result":{"tools":[{"name":"look"}]}}'; read d
        """#
        let launcher = WatchedLauncher()
        let tools = try await MCPToolList.list(Self.server(answers), processes: launcher, timeout: .seconds(60))
        #expect(tools == [MCPTool(name: "look", readOnly: false)])
        #expect(await launcher.outputIsClosed(), "the pipe the server wrote its answers to is still open")
    }

    @Test func aServersOutputIsClosedWhenItNeverAnswers() async {
        let launcher = WatchedLauncher()
        await #expect(throws: MCPToolListError.timedOut) {
            try await MCPToolList.list(Self.server("exec sleep 120"), processes: launcher, timeout: .milliseconds(300))
        }
        #expect(await launcher.outputIsClosed(), "the pipe of a server that never answered is still open")
    }

    @Test func aServersOutputIsClosedWhenItCannotStart() async {
        let launcher = WatchedLauncher(refuses: true)
        await #expect(throws: MCPToolListError.failed) {
            try await MCPToolList.list(Self.server("exit 0"), processes: launcher, timeout: .seconds(60))
        }
        #expect(await launcher.outputIsClosed(), "the pipe of a server that didn't start is still open")
    }

    static func server(_ script: String) -> MCPServer {
        MCPServer(name: "probe", transport: .stdio(command: "/bin/sh", args: ["-c", script], env: [:]))
    }
}

private final class WatchedLauncher: ProcessLauncher, @unchecked Sendable {
    private struct Refused: Error {}

    private let real = FoundationProcessLauncher()
    private let refuses: Bool
    private let writingEnd = Locked<Int32>(initialState: -1)

    init(refuses: Bool = false) { self.refuses = refuses }

    deinit {
        let end = writingEnd.withLock { $0 }
        if end >= 0 { close(end) }
    }

    var canLaunch: Bool { true }
    var environment: [String: String] { real.environment }
    var loginEnvironment: [String: String] { real.loginEnvironment }
    func isRunnable(_ program: URL) -> Bool { true }

    func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess {
        if case let .pipe(output) = spec.standardOutput {
            let copy = fcntl(output.fileHandleForWriting.fileDescriptor, F_DUPFD_CLOEXEC, 0)
            writingEnd.withLock { $0 = copy }
        }
        if refuses { throw Refused() }
        return try real.launch(spec)
    }

    func outputIsClosed(within limit: TimeInterval = 20) async -> Bool {
        let end = writingEnd.withLock { $0 }
        guard end >= 0 else { return false }
        let deadline = Date().addingTimeInterval(limit)
        while Date() < deadline {
            var asked = pollfd(fd: end, events: Int16(POLLOUT), revents: 0)
            if poll(&asked, 1, 0) > 0, Int32(asked.revents) & (Int32(POLLERR) | Int32(POLLHUP)) != 0 { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }
}
#endif
