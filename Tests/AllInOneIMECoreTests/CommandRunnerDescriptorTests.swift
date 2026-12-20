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
        let runsBefore = CommandRunner.liveRuns
        let descriptorsBefore = try await Self.fewestOpenDescriptors(samples: 5, every: .milliseconds(50))
        let started = ContinuousClock.now
        let text = try await Self.runWithBackgroundChild(marker: marker)
        #expect(text.contains("done"))
        var liveRuns = CommandRunner.liveRuns
        let settle = ContinuousClock.now + .milliseconds(500)
        while liveRuns != runsBefore, ContinuousClock.now < settle {
            try await Task.sleep(for: .milliseconds(50))
            liveRuns = CommandRunner.liveRuns
        }
        #expect(!FileManager.default.fileExists(atPath: marker), "the background child ended before the check, so the test proves nothing")
        #expect(liveRuns == runsBefore, "a finished command still has \(liveRuns - runsBefore) run alive while its background child holds the output open")
        while !FileManager.default.fileExists(atPath: marker), ContinuousClock.now - started < .seconds(10) {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(FileManager.default.fileExists(atPath: marker), "the background child did not survive its write after the command finished")
        let descriptorsAfter = try await Self.fewestOpenDescriptors(samples: 20, every: .milliseconds(50))
        #expect(descriptorsAfter - descriptorsBefore <= Self.allowedGrowth, "descriptors stayed open after the background child ended (\(descriptorsBefore) before, \(descriptorsAfter) after)")
    }
}
