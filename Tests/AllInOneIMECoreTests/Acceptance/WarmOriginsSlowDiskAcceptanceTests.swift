import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct WarmOriginsSlowDiskAcceptanceTests {
    static let anthropic = "https://api.anthropic.com:443"
    static let openai = "https://api.openai.com:443"
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static let hour: TimeInterval = 3600
    static let day: TimeInterval = 24 * 3600

    final class Disk: FileOps, @unchecked Sendable {
        let system = SystemFileOps()
        let began = DispatchSemaphore(value: 0)
        private let gate = DispatchSemaphore(value: 0)
        private let slow: Bool
        private let written = Locked(initialState: 0)

        init(slow: Bool) { self.slow = slow }

        var writes: Int { written.withLock { $0 } }
        func open() { gate.signal() }

        func writePrivate(_ data: Data, to url: URL, stagingIn staging: URL?) throws {
            began.signal()
            if slow {
                gate.wait()
                gate.signal()
            }
            try system.writePrivate(data, to: url, stagingIn: staging)
            written.withLock { $0 += 1 }
        }
        func swap(_ source: URL, into destination: URL, exists: Bool) throws { try system.swap(source, into: destination, exists: exists) }
        func recoverInterruptedSwaps(in folder: URL) { system.recoverInterruptedSwaps(in: folder) }
        func modificationDate(atPath path: String) -> Date? { system.modificationDate(atPath: path) }
        func trash(_ url: URL) throws { try system.trash(url) }
        func isQuarantined(_ url: URL) -> Bool { system.isQuarantined(url) }

        func use<Result>(_ body: () throws -> Result) rethrows -> Result {
            var platform = Platform.current
            platform.files = self
            return try Platform.$override.withValue(platform, operation: body)
        }
    }

    final class Clock: Sendable {
        private let time = Locked(initialState: WarmOriginsSlowDiskAcceptanceTests.start)
        var now: Date { time.withLock { $0 } }
        func pass(_ seconds: TimeInterval) { time.withLock { $0 += seconds } }
    }

    static func onItsThread(_ body: @escaping @Sendable () -> Void) -> DispatchSemaphore {
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            body()
            done.signal()
        }
        return done
    }

    static func atOnce<Value: Sendable>(_ ask: @escaping @Sendable () -> Value) -> Value? {
        let answer = Locked<Value?>(initialState: nil)
        let done = onItsThread {
            let value = ask()
            answer.withLock { $0 = value }
        }
        guard done.wait(timeout: .now() + 2) == .success else { return nil }
        return answer.withLock { $0 }
    }

    static func withFile(_ body: (URL) throws -> Void) throws {
        let folder = TestScratch.temporary("warm-disk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder.appendingPathComponent("warm-origins.json"))
    }

    static func kept(in file: URL) throws -> Set<String> {
        let read = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: String]
        return Set(try #require(read).keys)
    }

    static func bedrock(_ index: Int) -> String { "https://bedrock-runtime.warm-disk-\(index).amazonaws.com:443" }

    @Test func aSlowWriteHoldsUpNoQuestion() throws {
        let (openaiURL, anthropicURL) = (try #require(URL(string: "https://api.openai.com/v1")), try #require(URL(string: "https://api.anthropic.com")))
        try Self.withFile { file in
            let origins = WarmOrigins(file: file)
            origins.remember(Self.anthropic)
            let warmth = ConnectionWarmth(succeeded: origins, now: { 1000 })
            let disk = Disk(slow: true)
            let writer = Self.onItsThread { disk.use { origins.remember(Self.openai) } }
            defer { disk.open() }
            #expect(disk.began.wait(timeout: .now() + 20) == .success, "the premise: the file is being written")
            #expect(Self.atOnce { origins.knows(Self.anthropic) } == true, "knows, of one kept before")
            #expect(Self.atOnce { origins.knows(Self.openai) } == true, "knows, of the one being written")
            #expect(Self.atOnce { origins.knows(Self.bedrock(1)) } == false, "knows, of one never seen")
            #expect(Self.atOnce { warmth.due(anthropicURL) } == true, "due")
            #expect(Self.atOnce { warmth.due(openaiURL) } == true, "due, of the one being written")
            #expect(Self.atOnce { origins.latest { $0.contains("anthropic") } } == .some(Self.anthropic), "latest")
            #expect(disk.writes == 0, "the premise: still being written")
            disk.open()
            #expect(writer.wait(timeout: .now() + 20) == .success)
            let kept = try Self.kept(in: file)
            #expect(kept == [Self.anthropic, Self.openai])
        }
    }

    @Test func whatIsRememberedWhileAnotherWriteIsSlowIsInTheFileToo() throws {
        try Self.withFile { file in
            let origins = WarmOrigins(file: file)
            let disk = Disk(slow: true)
            defer { disk.open() }
            let first = Self.onItsThread { disk.use { origins.remember(Self.bedrock(0)) } }
            #expect(disk.began.wait(timeout: .now() + 20) == .success, "the premise: the file is being written")
            let others = (1...7).map { index in Self.onItsThread { disk.use { origins.remember(Self.bedrock(index)) } } }
            let known = Self.atOnce {
                while !(0...7).allSatisfy({ origins.knows(Self.bedrock($0)) }) { usleep(1000) }
                return true
            }
            #expect(known == true, "all are known before the first write ends")
            disk.open()
            for writer in [first] + others { #expect(writer.wait(timeout: .now() + 20) == .success) }
            let kept = try Self.kept(in: file)
            #expect(kept == Set((0...7).map(Self.bedrock)))
        }
    }

    @Test func manyThreadsAtOnceLoseNoProvider() throws {
        for round in 1...10 {
            try Self.withFile { file in
                let origins = WarmOrigins(file: file)
                DispatchQueue.concurrentPerform(iterations: 40) { origins.remember(Self.bedrock($0)) }
                let all = Set((0..<40).map(Self.bedrock))
                let kept = try Self.kept(in: file)
                #expect(kept == all, "round \(round)")
                let again = WarmOrigins(file: file)
                #expect(all.allSatisfy(again.knows), "round \(round)")
                #expect(!again.knows(Self.openai), "round \(round)")
            }
        }
    }

    @Test func anEntryOlderThanThirtyDaysIsDropped() throws {
        try Self.withFile { file in
            let clock = Clock()
            let origins = WarmOrigins(file: file, today: { clock.now })
            origins.remember(Self.anthropic)
            clock.pass(30 * Self.day - 1)
            #expect(origins.knows(Self.anthropic) && WarmOrigins(file: file, today: { clock.now }).knows(Self.anthropic))
            clock.pass(2)
            #expect(!origins.knows(Self.anthropic) && !WarmOrigins(file: file, today: { clock.now }).knows(Self.anthropic))
            origins.remember(Self.openai)
            let kept = try Self.kept(in: file)
            #expect(kept == [Self.openai])
        }
    }

    @Test func anEntryIsWrittenAgainOnlyAfterADay() throws {
        try Self.withFile { file in
            let (clock, disk) = (Clock(), Disk(slow: false))
            disk.use {
                let origins = WarmOrigins(file: file, today: { clock.now })
                origins.remember(Self.anthropic)
                origins.remember(Self.anthropic)
                #expect(disk.writes == 1, "\(disk.writes)")
                clock.pass(Self.day - 1)
                let later = WarmOrigins(file: file, today: { clock.now })
                later.remember(Self.anthropic)
                #expect(disk.writes == 1, "within a day: \(disk.writes)")
                clock.pass(1)
                WarmOrigins(file: file, today: { clock.now }).remember(Self.anthropic)
                #expect(disk.writes == 2, "after a day: \(disk.writes)")
                later.remember(Self.openai)
                #expect(disk.writes == 3, "another provider at once: \(disk.writes)")
            }
        }
    }

    @Test func withoutAFileNothingIsWritten() {
        let disk = Disk(slow: false)
        disk.use {
            let origins = WarmOrigins(file: nil)
            for origin in [Self.anthropic, Self.openai] { origins.remember(origin) }
            #expect(origins.knows(Self.anthropic) && origins.knows(Self.openai) && !origins.knows(Self.bedrock(1)))
        }
        #expect(disk.writes == 0)
    }
}
