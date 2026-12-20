import Foundation
import Testing

struct Review076ProcessSourceTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func terminationHandlerDoesNotRetainItsOwnProcess() throws {
        let launcher = try Self.source("Sources/AllInOneIMECore/Platform/FoundationProcessLauncher.swift")
        #expect(!launcher.contains("process.terminationHandler = { _ in child.ended(nil) }"),
                "Process retains its handler, which retains the child and Process again")
    }

    @Test func exitWatchDoesNotWaitOnAnUnprotectedPid() throws {
        let launcher = try Self.source("Sources/AllInOneIMECore/Platform/FoundationProcessLauncher.swift")
        #expect(!launcher.contains("waitid(P_PID, id_t(pid)"),
                "the exit watcher can collect a different child if this PID is reused")
    }

    @Test func processTreeCheckDoesNotEquateGroupExistenceWithRunning() throws {
        let launcher = try Self.source("Sources/AllInOneIMECore/Platform/FoundationProcessLauncher.swift")
        #expect(!launcher.contains("var treeIsRunning: Bool { groupExists(process.processIdentifier) }"),
                "kill(group, 0) reports a group whose last member is a zombie as running")
    }

    @Test func muslUsesTheEarlyExitWatcher() throws {
        let launcher = try Self.source("Sources/AllInOneIMECore/Platform/FoundationProcessLauncher.swift")
        #expect(!launcher.contains("#if canImport(Glibc)\n        let child = FoundationProcess(process, onExit: spec.onExit)"),
                "Musl uses the late Foundation termination handler while background jobs hold inherited pipes")
    }

    @Test func processOutputTestsDoNotRequireTheUnixShellOnWindows() throws {
        let tests = try Self.source("Tests/AllInOneIMECoreTests/ProcessOutputTests.swift")
        #expect(!tests.contains("URL(fileURLWithPath: \"/bin/sh\")"),
                "ProcessOutputTests hard-codes a shell absent on Windows")
    }
}
