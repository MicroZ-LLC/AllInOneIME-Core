import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct KeysWhileTheAgentStartsAcceptanceTests {
    typealias Rig = AgentQuestionRig

    final class Launcher: ClaudeSessionLauncher, @unchecked Sendable {
        enum Pace: Sendable {
            case atOnce
            case after(TimeInterval)
            case onceLetGo
        }

        static let patience: TimeInterval = 30

        let fake = FakeClaude()
        private let pace: Pace
        private let letItGo = DispatchSemaphore(value: 0)
        private let state = Locked<(starts: Int, started: Int)>(initialState: (0, 0))

        init(_ pace: Pace) { self.pace = pace }

        var starts: Int { state.withLock { $0.starts } }
        var isStarting: Bool { state.withLock { $0.starts > 0 && $0.started == 0 } }

        func letGo() { for _ in 0..<8 { letItGo.signal() } }

        func start(_ arguments: [String], in directory: URL, output: @escaping @Sendable (Data) -> Void,
                   exited: @escaping @Sendable (Int32, String) -> Void) throws -> any ClaudeSessionProcess {
            state.withLock { $0.starts += 1 }
            defer { state.withLock { $0.started += 1 } }
            switch pace {
            case .atOnce: break
            case let .after(seconds): Thread.sleep(forTimeInterval: seconds)
            case .onceLetGo: _ = letItGo.wait(timeout: .now() + Self.patience)
            }
            return try fake.start(arguments, in: directory, output: output, exited: exited)
        }
    }

    enum Leaving: CaseIterable, Sendable {
        case escape, anotherField

        func leave(_ rig: Rig) {
            switch self {
            case .escape: for _ in 0..<3 where rig.host.composer.isLevelTwo || rig.host.panel != nil { rig.host.press(FakeHost.escape) }
            case .anotherField: rig.leaveAndComeBack()
            }
        }
    }

    static func keys(_ request: String) -> [KeyEvent] {
        request.map { $0 == "@" ? FakeHost.at : $0 == " " ? FakeHost.space : k(String($0)) }
    }

    static func slowest(_ keys: [KeyEvent], in rig: Rig) -> TimeInterval {
        keys.map { key in
            let before = ProcessInfo.processInfo.systemUptime
            rig.host.press(key)
            return ProcessInfo.processInfo.systemUptime - before
        }.max() ?? 0
    }

    @Test(arguments: Leaving.allCases)
    func aNewQuestionIsTypedWhileTheAgentOfTheLastOneIsStillBeingStarted(_ leaving: Leaving) async throws {
        try await withInterfaceLanguage("en") {
            let launcher = Launcher(.onceLetGo), rig = Rig(fake: launcher.fake, startedBy: launcher)
            defer {
                launcher.letGo()
                rig.end()
            }
            for key in Self.keys("@question john") { rig.host.press(key) }
            rig.host.press(FakeHost.enter)
            let starts = rig.host.settle(timeout: Rig.patience) { launcher.isStarting }
            try #require(starts, "the premise: the agent is being started")
            leaving.leave(rig)
            #expect(launcher.isStarting, "leaving the question waited for the agent")
            for key in Self.keys("@question mary") {
                rig.host.press(key)
                #expect(launcher.isStarting, "\(key.characters) waited for the agent: \(rig.host.composer.draft)")
                guard launcher.isStarting else { return }
            }
            #expect(rig.host.composer.draft == "@question mary", "\(rig.host.composer.draft)")
        }
    }

    @Test func aQuestionIsTypedAndSentWhileTheAgentIsStillBeingStarted() async throws {
        try await withInterfaceLanguage("en") {
            let launcher = Launcher(.onceLetGo), rig = Rig(fake: launcher.fake, startedBy: launcher)
            defer {
                launcher.letGo()
                rig.end()
            }
            rig.openQuestion()
            let starts = rig.host.settle(timeout: Rig.patience) { launcher.isStarting }
            try #require(starts, "the premise: the agent is warmed up")
            for key in Self.keys("who is john") + [FakeHost.enter] {
                rig.host.press(key)
                #expect(launcher.isStarting, "\(key.characters.debugDescription) waited for the agent")
                guard launcher.isStarting else { return }
            }
            launcher.letGo()
            rig.host.settle(timeout: Rig.patience) { rig.fake.last.map { !Rig.sent(to: $0).isEmpty } == true }
            #expect(rig.fake.processes.map(Rig.sent) == [[.init(text: "who is john")]], "\(launcher.starts) starts")
        }
    }

    @Test func noKeyIsSlowerThanWithAnAgentThatStartsAtOnce() async throws {
        try await withInterfaceLanguage("en") {
            func slowest(_ pace: Launcher.Pace) throws -> TimeInterval {
                let launcher = Launcher(pace), rig = Rig(fake: launcher.fake, startedBy: launcher)
                defer { rig.end() }
                let first = Self.slowest(Self.keys("@question john") + [FakeHost.enter], in: rig)
                let starts = rig.host.settle(timeout: Rig.patience) { launcher.starts > 0 }
                try #require(starts, "the premise: the agent is started")
                let left = Self.slowest([FakeHost.escape, FakeHost.escape], in: rig)
                return max(first, left, Self.slowest(Self.keys("@question"), in: rig))
            }
            let slow = try (0..<5).map { _ in try slowest(.after(0.2)) }, atOnce = try (0..<5).map { _ in try slowest(.atOnce) }
            let (best, usual) = (try #require(slow.min()), try #require(atOnce.max()))
            #expect(best < usual + 0.05, "the slowest key of each round took \(slow), with an agent that starts at once \(atOnce)")
        }
    }
}
