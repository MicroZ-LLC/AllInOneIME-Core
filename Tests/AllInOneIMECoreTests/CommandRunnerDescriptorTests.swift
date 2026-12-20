import Foundation
import Testing
@testable import AllInOneIMECore

struct CommandRunnerDescriptorTests {
    static let runs = 80
    static let allowedGrowth = 20

    static var descriptorFolder: String {
        #if os(Linux)
        return "/proc/self/fd"
        #else
        return "/dev/fd"
        #endif
    }

    static func openDescriptors() throws -> Int {
        try FileManager.default.contentsOfDirectory(atPath: descriptorFolder).count
    }

    static func fewestOpenDescriptors(samples: Int, every pause: Duration) async throws -> Int {
        var fewest = Int.max
        for _ in 0..<samples {
            fewest = try min(fewest, openDescriptors())
            try await Task.sleep(for: pause)
        }
        return fewest
    }

    static func runToItsEnd(_ command: CustomCommand) async throws {
        for try await _ in CommandRunner.run(command, input: "", environment: ["PATH": "/usr/bin:/bin"]) {}
    }

    @Test func commandsRunToTheirEndLeaveNoDescriptorOpen() async throws {
        let printing = CustomCommand(name: "both", type: .run, argv: ["sh", "-c", "echo out; echo err >&2"])
        try await Self.runToItsEnd(printing)
        let before = try await Self.fewestOpenDescriptors(samples: 5, every: .milliseconds(50))
        for _ in 0..<Self.runs { try await Self.runToItsEnd(printing) }
        let after = try await Self.fewestOpenDescriptors(samples: 20, every: .milliseconds(50))
        #expect(after - before <= Self.allowedGrowth, "\(Self.runs) commands run to their end left \(after - before) descriptors open (\(before) before, \(after) after)")
    }

    static let inputBytes = 1024 * 1024

    static func runWithBackgroundChild(marker: String) async throws -> String {
        let script = "(sleep 5; echo late; echo ok > \"$1\") & echo done"
        let command = CustomCommand(name: "background", type: .run, argv: ["sh", "-c", script, "sh", marker],
                                    stdin: String(repeating: "a", count: inputBytes))
        var rawText = ""
        for try await update in CommandRunner.run(command, input: "", environment: ["PATH": "/usr/bin:/bin"]) where update.isFinal {
            rawText = update.rawText
        }
        return rawText
    }

    @Test func aFinishedCommandIsFreedWhileItsBackgroundChildStillWrites() async throws {
        let marker = NSTemporaryDirectory() + "background-child-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: marker) }
        let descriptorsBefore = try await Self.fewestOpenDescriptors(samples: 5, every: .milliseconds(50))
        let started = ContinuousClock.now
        let text = try await Self.runWithBackgroundChild(marker: marker)
        #expect(text.contains("done"))
        var liveRuns = CommandRunner.liveRuns(argvContaining: marker)
        let settle = ContinuousClock.now + .milliseconds(500)
        while liveRuns != 0, ContinuousClock.now < settle {
            try await Task.sleep(for: .milliseconds(50))
            liveRuns = CommandRunner.liveRuns(argvContaining: marker)
        }
        #expect(!FileManager.default.fileExists(atPath: marker), "the background child ended before the check, so the test proves nothing")
        #expect(liveRuns == 0, "a finished command still has \(liveRuns) run alive while its background child holds the output open")
        while !FileManager.default.fileExists(atPath: marker), ContinuousClock.now - started < .seconds(10) {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(FileManager.default.fileExists(atPath: marker), "the background child did not survive its write after the command finished")
        let descriptorsAfter = try await Self.fewestOpenDescriptors(samples: 20, every: .milliseconds(50))
        #expect(descriptorsAfter - descriptorsBefore <= Self.allowedGrowth, "descriptors stayed open after the background child ended (\(descriptorsBefore) before, \(descriptorsAfter) after)")
    }

    static func pattern(_ count: Int) -> String {
        String((0..<count).map { Character(UnicodeScalar(UInt8(97 + $0 % 26))) })
    }

    static func runToItsResult(_ command: CustomCommand) async throws -> String {
        var rawText = ""
        for try await update in CommandRunner.run(command, input: "", environment: ["PATH": "/usr/bin:/bin"]) where update.isFinal {
            rawText = update.rawText
        }
        return rawText
    }

    @Test func aBackgroundChildGetsAllOfItsInputAfterTheCommandEnds() async throws {
        let target = NSTemporaryDirectory() + "late-input-\(UUID().uuidString)"
        let go = target + ".go"
        defer {
            try? FileManager.default.removeItem(atPath: target)
            try? FileManager.default.removeItem(atPath: go)
        }
        let input = Self.pattern(Self.inputBytes)
        let script = "exec 3<&0; (n=0; while [ ! -e \"$2\" ] && [ $n -lt 1000 ]; do sleep 0.05; n=$((n+1)); done; cat <&3 > \"$1\") >/dev/null 2>&1 & exit 0"
        let command = CustomCommand(name: "late-reader", type: .run, argv: ["sh", "-c", script, "sh", target, go], stdin: input)
        _ = try await Self.runToItsResult(command)
        #expect(!FileManager.default.fileExists(atPath: target), "the child read before the command ended, so the test proves nothing")
        FileManager.default.createFile(atPath: go, contents: Data())
        let expected = Data(input.utf8)
        var received = Data()
        let started = ContinuousClock.now
        while ContinuousClock.now - started < .seconds(30) {
            received = (try? Data(contentsOf: URL(fileURLWithPath: target))) ?? Data()
            if received.count >= expected.count { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(received == expected, "the background child received \(received.count) of \(expected.count) bytes")
    }

    @Test func anAbandonedReaderDoesNotKeepTheInputForever() async throws {
        let token = "abandoned-\(UUID().uuidString)"
        let script = "exec 3<&0; (sleep 1) >/dev/null 2>&1 & exit 0"
        let command = CustomCommand(name: "abandoned", type: .run, argv: ["sh", "-c", script, "sh", token],
                                    stdin: Self.pattern(Self.inputBytes))
        _ = try await Self.runToItsResult(command)
        let deadline = ContinuousClock.now + .seconds(6)
        var feeders = CommandRunner.liveFeeders(argvContaining: token)
        var runs = CommandRunner.liveRuns(argvContaining: token)
        while feeders + runs != 0, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
            feeders = CommandRunner.liveFeeders(argvContaining: token)
            runs = CommandRunner.liveRuns(argvContaining: token)
        }
        #expect(runs == 0, "\(runs) run still alive after the child ended")
        #expect(feeders == 0, "\(feeders) input writer still alive after the only reader ended")
    }
}
