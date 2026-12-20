import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

struct FollowupCSessionLaunchTests {
    let folder = TestScratch.temporary("followupc-session-launch-\(UUID().uuidString)")

    #if !os(Windows)
    final class RefusingLauncher: ProcessLauncher, @unchecked Sendable {
        struct Refused: Error {}
        private let tries = Locked(initialState: 0)

        var launches: Int { tries.withLock { $0 } }
        var canLaunch: Bool { true }
        var environment: [String: String] { [:] }
        var loginEnvironment: [String: String] { [:] }
        func isRunnable(_ program: URL) -> Bool { true }

        func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess {
            tries.withLock { $0 += 1 }
            throw Refused()
        }
    }

    static func openDescriptors() -> Int {
        for folder in ["/proc/self/fd", "/dev/fd"] {
            if let names = try? FileManager.default.contentsOfDirectory(atPath: folder) { return names.count }
        }
        return -1
    }

    static func descriptorLimit() -> Int {
        let limit = sysconf(Int32(_SC_OPEN_MAX))
        return limit > 0 ? limit : Int(Int32.max)
    }

    static func drained(_ body: () -> Void) {
        #if canImport(Darwin)
        autoreleasepool(invoking: body)
        #else
        body()
        #endif
    }

    @Test func startsThatFailToLaunchLeaveNoDescriptorsOpen() async throws {
        let platform = RefusingLauncher()
        let launcher = ProcessClaudeSessionLauncher(processes: platform, executable: { URL(fileURLWithPath: "/bin/sh") },
                                                    environment: { [:] })
        let failures = Locked(initialState: [String]())
        let start = { [folder] in
            Self.drained {
                do {
                    _ = try launcher.start(["--print"], in: folder, output: { _ in }, exited: { _, _ in })
                    failures.withLock { $0.append("started though its launch threw") }
                } catch let error as ClaudeSessionError {
                    if case .cannotLaunch = error { return }
                    failures.withLock { $0.append("\(error)") }
                } catch {
                    failures.withLock { $0.append("\(error)") }
                }
            }
        }
        start()
        let before = Self.openDescriptors()
        try #require(before > 0, "no list of this process's descriptors")
        let starts = min(200, (Self.descriptorLimit() - before - 256) / 6)
        try #require(starts >= 20, "too few descriptors left to start: \(before) open of \(Self.descriptorLimit())")
        for _ in 0..<starts { start() }
        #expect(platform.launches == starts + 1)
        #expect(failures.withLock { $0 }.isEmpty, "\(failures.withLock { $0 }.prefix(3))")

        let slack = 60
        let settled = await Timing.eventually(within: 5) { Self.openDescriptors() < before + slack }
        #expect(settled, """
            \(Self.openDescriptors() - before) more descriptors open after \(starts) starts that failed to launch \
            (\(before) before them)
            """)
    }
    #endif

    static let filler = (0..<20_000).map { (String(format: "FILLER_%06d", $0), String(repeating: "x", count: 24)) }

    static func userSettings(_ round: String, filler: Int = 0) throws -> Data {
        var env = Dictionary(uniqueKeysWithValues: Self.filler.prefix(filler))
        env["ROUND"] = round
        return try JSONSerialization.data(withJSONObject: ["env": env, "theme": "dark"], options: [.sortedKeys])
    }

    static func written(_ file: URL) -> (data: Data?, mode: Int?, parses: Bool) {
        let data = try? Data(contentsOf: file)
        let mode = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.posixPermissions] as? Int
        let parses = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } is [String: Any]
        return (data, mode, parses)
    }

    @Test func twoStartsAtOnceLeaveTheNewestProviderSettings() async throws {
        let store = ClaudeSessionStore(directory: folder.appendingPathComponent("session"), files: [])
        let user = folder.appendingPathComponent("settings.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var stale: [String] = []
        for round in 0..<8 {
            let older = try Self.userSettings("older \(round)", filler: 20_000), newer = try Self.userSettings("newer \(round)")
            try older.write(to: user, options: .atomic)
            let delay = [0.5, 1.0, 2.0, 4.0][round % 4] / 1_000
            let begun = Locked(initialState: false)
            let slow = Task.detached { () -> URL? in
                begun.withLock { $0 = true }
                return store.writeProviderSettings(from: user)
            }
            let quick = Task.detached { () throws -> URL? in
                while !begun.withLock({ $0 }) { await Task.yield() }
                usleep(UInt32(delay * 1_000_000))
                try newer.write(to: user, options: .atomic)
                return store.writeProviderSettings(from: user)
            }
            let (first, second) = (await slow.value, try await quick.value)
            #expect(first != nil && second != nil, "round \(round): a start got no settings file")
            let file = try #require(second ?? first)
            let now = Self.written(file)
            #expect(now.mode == 0o600, "round \(round): the provider settings file's mode is \(String(now.mode ?? -1, radix: 8))")
            #expect(now.parses, "round \(round): the provider settings file isn't a JSON object")
            if now.data != ClaudeSession.providerSettings(newer) {
                let older = now.data.map { $0 == ClaudeSession.providerSettings(older) } ?? false
                stale.append("round \(round) (\(delay * 1_000) ms): \(older ? "the older settings" : "neither")")
            }
        }
        #expect(stale.isEmpty, "the folder kept settings from before the user's change: \(stale)")
    }

    @Test func startsAtOnceEachGetTheWholeProviderSettings() async throws {
        let store = ClaudeSessionStore(directory: folder.appendingPathComponent("session"), files: [])
        let user = folder.appendingPathComponent("settings.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let settings = try Self.userSettings("as it is", filler: 500)
        try settings.write(to: user, options: .atomic)
        let missing = Locked(initialState: 0)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    for _ in 0..<40 {
                        if store.writeProviderSettings(from: user) == nil { missing.withLock { $0 += 1 } }
                    }
                }
            }
        }
        #expect(missing.withLock { $0 } == 0, "\(missing.withLock { $0 }) of 320 starts got no settings file")
        let now = Self.written(store.providerSettingsFile)
        #expect(now.data == ClaudeSession.providerSettings(settings), "the file doesn't hold the user's provider settings")
        #expect(now.mode == 0o600, "its mode is \(String(now.mode ?? -1, radix: 8))")
        #expect(now.parses)
    }
}
