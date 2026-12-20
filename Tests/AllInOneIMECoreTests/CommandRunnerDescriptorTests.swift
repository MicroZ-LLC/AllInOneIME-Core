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

    static let inputBytes = 128 * 1024 * 1024
    static let allowedMemoryGrowth = 64 * 1024 * 1024

    static func memoryFootprint() throws -> Int {
        #if os(Linux)
        let statm = try String(contentsOfFile: "/proc/self/statm", encoding: .utf8)
        let pages = try #require(statm.split(separator: " ").dropFirst().first.flatMap { Int($0) })
        return pages * Int(sysconf(Int32(_SC_PAGESIZE)))
        #else
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        try #require(status == KERN_SUCCESS)
        return Int(info.phys_footprint)
        #endif
    }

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
        let before = try Self.memoryFootprint()
        let started = ContinuousClock.now
        let text = try await Self.runWithBackgroundChild(marker: marker)
        #expect(text.contains("done"))
        var growth = try Self.memoryFootprint() - before
        let deadline = ContinuousClock.now + .seconds(2)
        while growth > Self.allowedMemoryGrowth, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
            growth = try Self.memoryFootprint() - before
        }
        #expect(!FileManager.default.fileExists(atPath: marker), "the background child ended before the check, so the test proves nothing")
        #expect(growth <= Self.allowedMemoryGrowth, "a finished command still holds its input \(growth) bytes above the start, 2 s after its result, while its background child holds the output open")
        while !FileManager.default.fileExists(atPath: marker), ContinuousClock.now - started < .seconds(8) {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(FileManager.default.fileExists(atPath: marker), "the background child did not survive its write after the command finished")
    }
}
