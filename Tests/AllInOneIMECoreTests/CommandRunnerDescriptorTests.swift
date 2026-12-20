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

    static func openDescriptors() -> Int {
        ((try? FileManager.default.contentsOfDirectory(atPath: descriptorFolder)) ?? []).count
    }

    static func fewestOpenDescriptors(samples: Int, every pause: Duration) async throws -> Int {
        var fewest = Int.max
        for _ in 0..<samples {
            fewest = min(fewest, openDescriptors())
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
}
