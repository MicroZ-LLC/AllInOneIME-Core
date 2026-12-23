import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private struct WeakReadEnd {
    weak var handle: FileHandle?
}

private final class SeenReadEnds: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [WeakReadEnd] = []

    func add(_ pipe: Pipe) {
        lock.lock()
        seen.append(WeakReadEnd(handle: pipe.fileHandleForReading))
        lock.unlock()
    }

    var count: Int { lock.withLock { seen.count } }
    var alive: Int { lock.withLock { seen.filter { $0.handle != nil }.count } }
}

private struct RefusingLauncher: ProcessLauncher {
    let seen: SeenReadEnds
    var canLaunch: Bool { true }
    var environment: [String: String] { [:] }
    var loginEnvironment: [String: String] { [:] }

    func isRunnable(_ program: URL) -> Bool { true }

    func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess {
        for io in [spec.standardOutput, spec.standardError] {
            if case .pipe(let pipe) = io { seen.add(pipe) }
        }
        throw ProcessLaunchError.unsupported
    }
}

struct AWSProcessRunnerCleanupTests {
    static let launches = 40

    static func request(token: String, script: String = "echo ok") -> AWSProcessRequest {
        AWSProcessRequest(arguments: ["/bin/sh", "-c", script, "sh", token], environment: ["PATH": "/usr/bin:/bin"],
                          directory: URL(fileURLWithPath: NSTemporaryDirectory()), timeout: Double(Timing.longSleep))
    }

    @Test func launchesThatFailLeaveNoRunAndNoPipeBehind() async throws {
        let token = "failed-launches-\(UUID().uuidString)"
        let seen = SeenReadEnds()
        let platform = Platform(processes: RefusingLauncher(seen: seen))
        for _ in 0..<Self.launches {
            await Platform.$override.withValue(platform) {
                await #expect(throws: AWSProcessError.notFound("/bin/sh")) {
                    try await AWSProcessRunner.run(Self.request(token: token))
                }
            }
        }
        #expect(seen.count == 2 * Self.launches, "each failed launch offered its two pipes")
        let runsGone = await Timing.eventually(within: 30) { AWSProcessRunner.liveRuns(argvContaining: token) == 0 }
        #expect(runsGone, "\(AWSProcessRunner.liveRuns(argvContaining: token)) of \(Self.launches) runs whose launch failed are still alive")
        let pipesGone = await Timing.eventually(within: 30) { seen.alive == 0 }
        #expect(pipesGone, "\(seen.alive) of \(seen.count) pipes of failed launches are still open")
    }

    @Test func theOutputOfABackgroundChildIsReadAfterTheProgramEnded() async throws {
        let child = LateWritingChild()
        defer { child.remove() }
        let request = AWSProcessRequest(arguments: ["/bin/sh"] + child.argv.dropFirst(), environment: ["PATH": "/usr/bin:/bin"],
                                        directory: URL(fileURLWithPath: NSTemporaryDirectory()), timeout: Double(Timing.longSleep))
        let result = try await AWSProcessRunner.run(request)
        #expect(result.status == 0 && String(decoding: result.standardOutput, as: UTF8.self) == "done\n", "the program's own output")
        await child.expectAllItWritesIsRead()
    }

    @Test func launchesThatSucceedLeaveNoRunBehind() async throws {
        let token = "good-launches-\(UUID().uuidString)"
        for _ in 0..<Self.launches {
            let result = try await AWSProcessRunner.run(Self.request(token: token))
            #expect(result.status == 0)
            #expect(String(decoding: result.standardOutput, as: UTF8.self) == "ok\n")
        }
        let runsGone = await Timing.eventually(within: 30) { AWSProcessRunner.liveRuns(argvContaining: token) == 0 }
        #expect(runsGone, "\(AWSProcessRunner.liveRuns(argvContaining: token)) of \(Self.launches) finished runs are still alive")
    }
}
