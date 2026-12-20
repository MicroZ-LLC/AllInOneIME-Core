#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ProcessOutputTests {
    static func shell() throws -> URL {
        try #require(CommandRunner.resolve("sh", path: "/bin:/usr/bin"), "no sh in /bin or /usr/bin")
    }

    func run(_ arguments: [String], timeout: TimeInterval = 10,
             within: TimeInterval = 10) async throws -> Result<ProcessOutput.Result, any Error>? {
        let shell = try Self.shell()
        let result = Locked<Result<ProcessOutput.Result, any Error>?>(initialState: nil)
        DispatchQueue.global().async {
            let ran = Result {
                try ProcessOutput.run(shell, ["-c"] + arguments, timeout: timeout,
                                      processes: FoundationProcessLauncher())
            }
            result.withLock { $0 = ran }
        }
        let deadline = Date().addingTimeInterval(within)
        while Date() < deadline {
            if let ran = result.withLock({ $0 }) { return ran }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }

    func failure(_ result: Result<ProcessOutput.Result, any Error>?) -> (any Error)? {
        if case let .failure(error) = result { return error }
        return nil
    }

    @Test func everyProgramsEndIsSeenWithWhatItPrinted() async throws {
        for attempt in 0..<60 {
            let result = try await run(["printf out; printf err >&2; exit 3"])
            #expect((try? result?.get()) == ProcessOutput.Result(status: 3, output: Data("out".utf8), errors: Data("err".utf8)),
                    "attempt \(attempt): \(String(describing: result))")
            if result == nil { break }
        }
    }

    @Test func aProgramPastItsTimeIsEndedAndTimesOut() async throws {
        let started = Date()
        let result = try await run(["sleep 30"], timeout: 0.5, within: 10)
        #expect(result != nil)
        let error = failure(result)
        #expect(error as? ProcessOutput.TimedOut == ProcessOutput.TimedOut(program: "sh", seconds: 0.5),
                "\(String(describing: result))")
        let said = (error as? LocalizedError)?.errorDescription ?? ""
        #expect(said.contains("sh") && (said.contains("timed out") || said.contains("超时")), "\(said)")
        #expect(Date().timeIntervalSince(started) < 10)
    }

    @Test func ignoredTermAndOpenPipesStillReturn() async throws {
        let started = Date()
        let result = try await run(["trap '' TERM; while :; do sleep 1; done"], timeout: 0.2, within: 10)
        #expect(failure(result) as? ProcessOutput.TimedOut == ProcessOutput.TimedOut(program: "sh", seconds: 0.2),
                "\(String(describing: result))")
        #expect(Date().timeIntervalSince(started) < 10)
    }

    func inBackground<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            Thread { continuation.resume(returning: body()) }.start()
        }
    }

    @Test func itsInputIsWrittenWhileItsOutputIsRead() async throws {
        let input = Data(repeating: UInt8(ascii: "x"), count: 200_000)
        let shell = try Self.shell()
        let result = await inBackground {
            Result { try ProcessOutput.run(shell, ["-c", "cat"], input: input, timeout: 10,
                                           processes: FoundationProcessLauncher()) }
        }
        #expect(try result.get() == ProcessOutput.Result(status: 0, output: input, errors: Data()))
    }

    @Test func gatheredPastItsTimeKeepsWhatItPrinted() async throws {
        let started = Date()
        let shell = try Self.shell()
        let gathered = await inBackground {
            Result { try ProcessOutput.gather(shell,
                                              ["-c", "printf ready; trap '' TERM; while :; do sleep 1; done"], timeout: 0.5,
                                              processes: FoundationProcessLauncher()) }
        }
        let run = try gathered.get()
        #expect(run.timedOut && run.result.output == Data("ready".utf8), "\(run)")
        #expect(Date().timeIntervalSince(started) < 10)
    }

    @Test func whatItLeftRunningDoesntHoldTheRunUp() async throws {
        let folder = TestScratch.temporary("process-output-job-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ended = folder.appendingPathComponent("ended")
        let job = "i=0; while [ -d '\(folder.path)' ] && [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done; : > '\(ended.path)'"
        let shell = try Self.shell()
        let result = await inBackground {
            Result { try ProcessOutput.run(shell, ["-c", "printf done; (\(job)) & exit 0"],
                                           timeout: 30, processes: FoundationProcessLauncher()) }
        }
        #expect(try result.get() == ProcessOutput.Result(status: 0, output: Data("done".utf8), errors: Data()))
        #expect(!FileManager.default.fileExists(atPath: ended.path), "waited for the background job")
    }
}
#endif
