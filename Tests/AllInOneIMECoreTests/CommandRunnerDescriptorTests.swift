import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct CommandRunnerDescriptorTests {
    static let runs = 80
    static let allowedGrowth = 60

    static var descriptorFolder: String {
        #if os(Linux)
        return "/proc/self/fd"
        #else
        return "/dev/fd"
        #endif
    }

    static func openDescriptors() -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: descriptorFolder).count) ?? 0
    }

    static func runToItsEnd(_ command: CustomCommand) async throws {
        for try await _ in CommandRunner.run(command, input: "", environment: ["PATH": "/usr/bin:/bin"]) {}
    }

    @Test func commandsRunToTheirEndLeaveNoDescriptorOpen() async throws {
        let printing = CustomCommand(name: "both", type: .run, argv: ["sh", "-c", "echo out; echo err >&2"],
                                     timeoutSeconds: Double(Timing.longSleep))
        try await Self.runToItsEnd(printing)
        let before = Self.openDescriptors()
        try #require(before > 0, "no list of this process's descriptors")
        for _ in 0..<Self.runs { try await Self.runToItsEnd(printing) }
        let settled = await Timing.eventually(within: 5) { Self.openDescriptors() - before <= Self.allowedGrowth }
        #expect(settled, "\(Self.openDescriptors()) descriptors open after \(Self.runs) commands run to their end, \(before) before them")
    }

    static let inputBytes = 1024 * 1024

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
        let part = target + ".part"
        defer {
            try? FileManager.default.removeItem(atPath: part)
            try? FileManager.default.removeItem(atPath: target)
            try? FileManager.default.removeItem(atPath: go)
        }
        let input = Self.pattern(Self.inputBytes)
        let script = "exec 3<&0; (n=0; while [ ! -e \"$2\" ] && [ $n -lt 1000 ]; do sleep 0.05; n=$((n+1)); done; cat <&3 > \"$1.part\"; mv \"$1.part\" \"$1\") >/dev/null 2>&1 & exit 0"
        let command = CustomCommand(name: "late-reader", type: .run, argv: ["sh", "-c", script, "sh", target, go], stdin: input,
                                    timeoutSeconds: Double(Timing.longSleep))
        _ = try await Self.runToItsResult(command)
        #expect(!FileManager.default.fileExists(atPath: target), "the child read before the command ended, so the test proves nothing")
        FileManager.default.createFile(atPath: go, contents: Data())
        let ended = await Timing.eventually(within: 30) { FileManager.default.fileExists(atPath: target) }
        #expect(ended, "the background child never came to the end of its input")
        let expected = Data(input.utf8)
        let received = (try? Data(contentsOf: URL(fileURLWithPath: ended ? target : part))) ?? Data()
        #expect(received == expected, "the background child received \(received.count) of \(expected.count) bytes")
    }

    @Test func theOutputOfABackgroundChildIsReadAfterTheCommandEnded() async throws {
        let child = LateWritingChild()
        defer { child.remove() }
        let command = CustomCommand(name: "late-writer", type: .run, argv: child.argv, timeoutSeconds: Double(Timing.longSleep))
        let result = try await Self.runToItsResult(command)
        #expect(result.contains("done"), "the command's own output: \(result.debugDescription)")
        await child.expectAllItWritesIsRead()
    }

    @Test func anAbandonedReaderDoesNotKeepTheInputForever() async throws {
        let token = "abandoned-\(UUID().uuidString)"
        let script = "exec 3<&0; (sleep 1) >/dev/null 2>&1 & exit 0"
        let command = CustomCommand(name: "abandoned", type: .run, argv: ["sh", "-c", script, "sh", token],
                                    stdin: Self.pattern(Self.inputBytes), timeoutSeconds: Double(Timing.longSleep))
        _ = try await Self.runToItsResult(command)
        let ended = await Timing.eventually(within: 30) {
            CommandRunner.liveRuns(argvContaining: token) + CommandRunner.liveFeeders(argvContaining: token) == 0
        }
        #expect(ended, """
            after the only reader ended: \(CommandRunner.liveRuns(argvContaining: token)) run and \
            \(CommandRunner.liveFeeders(argvContaining: token)) input writer still alive
            """)
    }
}
