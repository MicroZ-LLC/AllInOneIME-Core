import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct FileReadAheadTests {
    private final class Count: @unchecked Sendable {
        private let lock = NSLock()
        private var total = 0

        @discardableResult
        func add(_ bytes: Int) -> Int {
            lock.lock()
            defer { lock.unlock() }
            total += bytes
            return total
        }

        var bytes: Int { add(0) }
    }

    private final class Box: @unchecked Sendable {
        var reader: FileReadAhead?
    }

    private func file(_ bytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("read-ahead-\(UUID().uuidString)")
        try Data(repeating: 7, count: bytes).write(to: url)
        return url
    }

    private func idle(_ reader: FileReadAhead) async {
        await withCheckedContinuation { done in reader.waitUntilIdle { done.resume() } }
    }

    @Test func aFileIsReadOnceUntilItIsLetGo() async throws {
        let url = try file(10_000)
        defer { try? FileManager.default.removeItem(at: url) }
        let count = Count()
        let reader = FileReadAhead(chunkBytes: 1000) { count.add($0) }
        reader.follow(url)
        reader.follow(url)
        await idle(reader)
        #expect(count.bytes == 10_000)
        reader.follow(nil)
        reader.follow(url)
        await idle(reader)
        #expect(count.bytes == 20_000)
    }

    @Test func lettingGoStopsTheReading() async throws {
        let url = try file(10_000)
        defer { try? FileManager.default.removeItem(at: url) }
        let (count, box) = (Count(), Box())
        box.reader = FileReadAhead(chunkBytes: 1000) {
            count.add($0)
            box.reader?.follow(nil)
        }
        let reader = try #require(box.reader)
        reader.follow(url)
        await idle(reader)
        #expect(count.bytes == 1000)
        box.reader = nil
    }

    @Test func aRemovedFileIsNotReadFurther() async throws {
        let url = try file(10_000)
        let count = Count()
        let reader = FileReadAhead(chunkBytes: 1000) {
            count.add($0)
            try? FileManager.default.removeItem(at: url)
        }
        reader.follow(url)
        await idle(reader)
        #expect(count.bytes == 1000)
    }
}
