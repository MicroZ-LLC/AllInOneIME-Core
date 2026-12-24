import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct PipeWriterTests {
    static let bound: TimeInterval = 5
    static let chunkSize = 64 * 1024
    static let sizeNoPipeHolds = 4 * 1024 * 1024

    final class Reading: Sendable {
        private let arrived = Locked<Data?>(initialState: nil)
        var data: Data? { arrived.withLock { $0 } }

        func start(from pipe: Pipe) {
            Thread.detachNewThread {
                let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
                try? pipe.fileHandleForReading.close()
                self.arrived.withLock { $0 = data }
            }
        }

        func ended() async -> Bool {
            await Timing.eventually(within: PipeWriterTests.bound) { data != nil }
        }
    }

    final class Failures: Sendable {
        private let calls = Locked(initialState: 0)
        var count: Int { calls.withLock { $0 } }
        func add() { calls.withLock { $0 += 1 } }
    }

    static func returnsInTime(_ body: @escaping @Sendable () -> Void) async -> Bool {
        let returned = Locked(initialState: false)
        Thread.detachNewThread {
            body()
            returned.withLock { $0 = true }
        }
        return await Timing.eventually(within: bound) { returned.withLock { $0 } }
    }

    static func pause() async {
        try? await Task.sleep(for: .milliseconds(200))
    }

    static func queue(_ count: Int, of chunk: Data = Data(count: chunkSize), in writer: PipeWriter, failures: Failures) async {
        let returned = await returnsInTime { for _ in 0..<count { writer.write(chunk, failed: { failures.add() }) } }
        #expect(returned, "queuing \(count) writes blocked the caller while nobody read")
    }

    static func leaveAWriteStuck(in writer: PipeWriter, failures: Failures) async {
        await queue(1, of: Data(count: sizeNoPipeHolds), in: writer, failures: failures)
        await pause()
    }

    @Test func writesArriveInOrderAndTheReaderSeesTheEndAfterClose() async throws {
        let pipe = Pipe(), reading = Reading(), failures = Failures()
        let writer = PipeWriter(pipe.fileHandleForWriting)
        reading.start(from: pipe)
        let chunks = (0..<200).map { Data(repeating: UInt8($0), count: 1000 + $0) }
        let accepted = chunks.map { writer.write($0, failed: { failures.add() }) }
        writer.close()
        try #require(await reading.ended(), "the reader never saw the end after close()")
        #expect(accepted.allSatisfy { $0 }, "a write before close() was refused")
        #expect(reading.data == chunks.reduce(Data(), +), "\(reading.data?.count ?? 0) bytes arrived, or in another order")
        #expect(failures.count == 0)
        #expect(!writer.write(Data("late".utf8)), "a write after close() was accepted")
    }

    @Test func writesAndCloseReturnWhileNobodyReadsAndEverythingQueuedStillArrives() async throws {
        let pipe = Pipe(), reading = Reading(), failures = Failures()
        let writer = PipeWriter(pipe.fileHandleForWriting)
        let chunks = (0..<8).map { Data(repeating: UInt8($0), count: Self.chunkSize) }
        let returned = await Self.returnsInTime {
            for chunk in chunks { writer.write(chunk, failed: { failures.add() }) }
            writer.close()
        }
        #expect(returned, "write() or close() blocked its caller while nobody read")
        reading.start(from: pipe)
        try #require(await reading.ended(), "the reader never saw the end after close()")
        #expect(reading.data == chunks.reduce(Data(), +), "\(reading.data?.count ?? 0) bytes arrived, or in another order")
        #expect(failures.count == 0)
    }

    @Test func stopGivesUpAStuckWriteAndClosesTheWritingEnd() async throws {
        let pipe = Pipe(), reading = Reading(), failures = Failures()
        let writer = PipeWriter(pipe.fileHandleForWriting)
        await Self.leaveAWriteStuck(in: writer, failures: failures)
        await Self.queue(8, in: writer, failures: failures)
        #expect(await Self.returnsInTime { writer.stop() }, "stop() blocked its caller behind the stuck write")
        await Self.pause()
        reading.start(from: pipe)
        try #require(await reading.ended(), "the reader never saw the end after stop()")
        let arrived = reading.data?.count ?? 0
        #expect(arrived < Self.sizeNoPipeHolds, "\(arrived) bytes arrived: the stuck write went on after stop()")
        #expect(!writer.write(Data("late".utf8)), "a write after stop() was accepted")
    }

    @Test func failedIsCalledOnceWhenTooManyWritesWaitBehindAStuckOne() async throws {
        let pipe = Pipe(), reading = Reading(), failures = Failures()
        let writer = PipeWriter(pipe.fileHandleForWriting)
        await Self.leaveAWriteStuck(in: writer, failures: failures)
        await Self.queue(PipeWriter.maxWaiting - 1, in: writer, failures: failures)
        await Self.pause()
        #expect(failures.count == 0, "failed was called before more than \(PipeWriter.maxWaiting) writes waited")
        await Self.queue(8, in: writer, failures: failures)
        let told = await Timing.eventually(within: Self.bound) { failures.count > 0 }
        #expect(told, "failed was never called although more than \(PipeWriter.maxWaiting) writes waited")
        await Self.pause()
        #expect(failures.count == 1, "failed was called \(failures.count) times")
        #expect(await Self.returnsInTime { writer.stop() }, "stop() blocked its caller behind the stuck write")
        reading.start(from: pipe)
        #expect(await reading.ended(), "the reader never saw the end after stop()")
    }
}
