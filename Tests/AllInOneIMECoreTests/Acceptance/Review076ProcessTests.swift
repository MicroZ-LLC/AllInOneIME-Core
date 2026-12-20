#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Review076ProcessTests {
    final class Kept: @unchecked Sendable {
        weak var process: (any LaunchedProcess)?
        weak var output: Pipe?
        weak var errors: Pipe?
        weak var input: Pipe?
        let told = Locked(initialState: 0)
    }

    static let shell = URL(fileURLWithPath: "/bin/sh")

    func runAndLetGo(_ script: String, into kept: Kept) throws {
        let output = Pipe(), errors = Pipe(), input = Pipe()
        let spec = LaunchSpec(executable: Self.shell, arguments: ["-c", script], standardInput: .pipe(input),
                              standardOutput: .pipe(output), standardError: .pipe(errors)) { [told = kept.told] _ in
            told.withLock { $0 += 1 }
        }
        let process = try FoundationProcessLauncher().launch(spec)
        (kept.process, kept.output, kept.errors, kept.input) = (process, output, errors, input)
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        _ = try? output.fileHandleForReading.readToEnd()
        _ = try? errors.fileHandleForReading.readToEnd()
    }

    func eventually(_ seconds: TimeInterval, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test func aProgramThatEndedIsFreedWithItsPipes() async throws {
        let kept = Kept()
        try runAndLetGo("printf out; exit 0", into: kept)
        #expect(await eventually(5) { kept.told.withLock { $0 } == 1 }, "its end told once")
        let freed = await eventually(5) { kept.process == nil && kept.output == nil && kept.errors == nil && kept.input == nil }
        #expect(freed, """
            still kept 5 s after it ended: \(kept.process == nil ? "" : "the launched process ")\
            \(kept.output == nil ? "" : "its output pipe ")\(kept.errors == nil ? "" : "its error pipe ")\
            \(kept.input == nil ? "" : "its input pipe")
            """)
    }

    static func openDescriptors() -> Int {
        for folder in ["/proc/self/fd", "/dev/fd"] {
            if let names = try? FileManager.default.contentsOfDirectory(atPath: folder) { return names.count }
        }
        return -1
    }

    @Test func programsStartedLeaveNoDescriptorsOpen() async throws {
        let warmUp = Kept()
        try runAndLetGo("exit 0", into: warmUp)
        let before = Self.openDescriptors()
        try #require(before > 0, "no list of this process's descriptors")
        for _ in 0..<40 { try runAndLetGo("exit 0", into: Kept()) }
        let settled = await eventually(5) { Self.openDescriptors() < before + 60 }
        #expect(settled, "\(Self.openDescriptors()) descriptors open after 40 programs, \(before) before them")
    }

    @Test func aTreeOfOnlyAnEndedProgramIsntRunning() async throws {
        let ended = Locked(initialState: false)
        let output = Pipe()
        let script = "if command -v setsid >/dev/null 2>&1; then setsid sleep 4 & fi; exit 0"
        let spec = LaunchSpec(executable: Self.shell, arguments: ["-c", script], standardInput: .null,
                              standardOutput: .pipe(output), standardError: .null) { _ in ended.withLock { $0 = true } }
        let process = try FoundationProcessLauncher().launch(spec)
        try #require(await eventually(3) { ended.withLock { $0 } }, "its end wasn't told within 3 s")
        #expect(!process.isRunning)
        #expect(await eventually(1) { !process.treeIsRunning },
                "nothing is left in its process group but the ended program itself, and its tree still counts as running")
        let started = Date()
        CommandRunner.stop([process], grace: 2)
        let took = Date().timeIntervalSince(started)
        #expect(took < 1, "stopping a tree that had already ended waited \(took) s of its 2 s grace")
    }

    @Test func aProgramsEndIsToldWhileItsBackgroundJobStillRuns() async throws {
        let told = Locked<Date?>(initialState: nil)
        let spec = LaunchSpec(executable: Self.shell, arguments: ["-c", "sleep 6 & exit 7"], standardInput: .null,
                              standardOutput: .null, standardError: .null) { _ in told.withLock { $0 = $0 ?? Date() } }
        let started = Date()
        let process = try FoundationProcessLauncher().launch(spec)
        defer { process.kill() }
        let waited = Locked<Date?>(initialState: nil)
        Thread {
            process.waitUntilExit()
            waited.withLock { $0 = Date() }
        }.start()
        let both = await eventually(3) { told.withLock { $0 } != nil && waited.withLock { $0 } != nil }
        let after = { (date: Date?) in date.map { String(format: "%.2f s", $0.timeIntervalSince(started)) } ?? "not yet" }
        #expect(both, "3 s after `exit 7`, its job still running: onExit \(after(told.withLock { $0 })), waitUntilExit \(after(waited.withLock { $0 }))")
        #expect(!process.isRunning)
        #expect(process.terminationStatus == 7)
        #expect(process.treeIsRunning, "its job is still in its process group")
    }
}
#endif
