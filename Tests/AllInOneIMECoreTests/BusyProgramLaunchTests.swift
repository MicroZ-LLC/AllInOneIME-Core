#if os(Linux)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct BusyProgramLaunchTests {
    static let pausesBetweenTries: Duration = .milliseconds(20)

    private static func withProgramOpenForWriting<T>(_ body: (URL) throws -> T) throws -> T {
        let program = TestScratch.temporary("busy-program-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: program) }
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: program)
        try RunnableFile.make(program)
        let writer = try FileHandle(forWritingTo: program)
        defer { try? writer.close() }
        return try body(program)
    }

    static func thisSystemRefusesIt() throws -> Bool {
        try withProgramOpenForWriting { program in
            let process = Process()
            process.executableURL = program
            do { try process.run() } catch { return true }
            process.waitUntilExit()
            return false
        }
    }

    @Test(.enabled("this system starts a program that is open for writing") { try thisSystemRefusesIt() })
    func aProgramOpenForWritingIsTriedAgainBeforeItsLaunchFails() throws {
        try Self.withProgramOpenForWriting { program in
            let started = ContinuousClock.now
            #expect(throws: (any Error).self) { try FoundationProcessLauncher().launch(LaunchSpec(executable: program)) }
            let took = ContinuousClock.now - started
            #expect(took >= Self.pausesBetweenTries, "given up after \(took), without the tries in between")
        }
    }
}
#endif
