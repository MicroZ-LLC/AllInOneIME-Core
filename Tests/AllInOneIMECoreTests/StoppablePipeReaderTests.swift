import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct StoppablePipeReaderTests {
    static let bound: TimeInterval = 5

    final class Reading: Sendable {
        private let state = Locked(initialState: (data: Data(), ends: 0))
        var data: Data { state.withLock { $0.data } }
        var ends: Int { state.withLock { $0.ends } }

        func reader(of pipe: Pipe) -> StoppablePipeReader {
            StoppablePipeReader(pipe.fileHandleForReading,
                                read: { chunk in self.state.withLock { $0.data.append(chunk) } },
                                ended: { self.state.withLock { $0.ends += 1 } })
        }

        func ended() async -> Bool {
            await Timing.eventually(within: StoppablePipeReaderTests.bound) { ends > 0 }
        }
    }

    static func write(_ data: Data, andClose pipe: Pipe) throws {
        if !data.isEmpty { try pipe.fileHandleForWriting.write(contentsOf: data) }
        try pipe.fileHandleForWriting.close()
    }

    static func bytes(_ count: Int) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: $0 % 251) })
    }

    static func room(in pipe: Pipe) -> Int {
        #if os(Linux)
        let getPipeSize: Int32 = 1032
        let size = Int(fcntl(pipe.fileHandleForWriting.fileDescriptor, getPipeSize))
        return size > 0 ? size : 4096
        #elseif os(Windows)
        return 4096
        #else
        return 64 * 1024
        #endif
    }

    @Test(arguments: [0, 1, 4096, 4097, 48 * 1024])
    func whatWasWrittenAndClosedBeforeTheReaderIsMadeIsReadAndEndsOnce(count: Int) async throws {
        for round in 0..<20 {
            let pipe = Pipe(), reading = Reading()
            let sent = Self.bytes(min(count, Self.room(in: pipe)))
            try Self.write(sent, andClose: pipe)
            let reader = reading.reader(of: pipe)
            defer { reader.stop() }
            try #require(await reading.ended(), "round \(round): never ended, \(reading.data.count) of \(sent.count) bytes read")
            try await Task.sleep(for: .milliseconds(5))
            try #require(reading.ends == 1, "round \(round): ended \(reading.ends) times")
            try #require(reading.data == sent, "round \(round): \(reading.data.count) of \(sent.count) bytes read")
        }
    }

    @Test(arguments: [0, 6, 48 * 1024])
    func aWriteAndCloseFromAnotherThreadAfterTheReaderIsMadeIsReadAndEndsOnce(count: Int) async throws {
        let sent = Self.bytes(count)
        for round in 0..<100 {
            let pipe = Pipe(), reading = Reading()
            let reader = reading.reader(of: pipe)
            defer { reader.stop() }
            let delay = Double(round % 10) * 0.0002
            let failure = Locked<String?>(initialState: nil)
            Thread.detachNewThread {
                Thread.sleep(forTimeInterval: delay)
                do {
                    try Self.write(sent, andClose: pipe)
                } catch {
                    failure.withLock { $0 = "\(error)" }
                }
            }
            try #require(await reading.ended(), "round \(round): never ended, \(reading.data.count) of \(count) bytes read")
            try await Task.sleep(for: .milliseconds(2))
            try #require(failure.withLock { $0 } == nil)
            try #require(reading.ends == 1, "round \(round): ended \(reading.ends) times")
            try #require(reading.data == sent, "round \(round): \(reading.data.count) of \(count) bytes read")
        }
    }

    @Test func aProcessThatPrintsALineAndExitsIsHeardEveryTime() async throws {
        let folder = TestScratch.temporary("pipe-reader-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appendingPathComponent("claude")
        try Data("#!/bin/sh\necho 'one line'\n".utf8).write(to: program)
        try RunnableFile.make(program)
        let launcher = ProcessClaudeSessionLauncher(processes: FoundationProcessLauncher(), executable: { program },
                                                    environment: { [:] })
        for round in 0..<20 {
            let lines = Locked<[Data]>(initialState: [])
            let exits = Locked<[Int32]>(initialState: [])
            let process = try launcher.start([], in: folder, output: { line in lines.withLock { $0.append(line) } },
                                             exited: { status, _ in exits.withLock { $0.append(status) } })
            let told = await Timing.eventually(within: Self.bound) { !exits.withLock { $0 }.isEmpty }
            if !told { process.kill() }
            try #require(told, "round \(round): its end never told")
            try #require(exits.withLock { $0 } == [0], "round \(round)")
            try #require(lines.withLock { $0 } == [Data("one line".utf8)], "round \(round)")
        }
    }
}
