import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Issue67Tests {
    enum Failure: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case timedOut
        case tooMuchOutput
        case silentExit
        var testDescription: String { rawValue }

        var error: CommandRunner.RunError {
            switch self {
            case .timedOut: return .timedOut(10)
            case .tooMuchOutput: return .tooMuchOutput
            case .silentExit: return .failed(status: 2, message: "")
            }
        }

        var chinese: String {
            switch self {
            case .timedOut: return "运行超过 10 秒，已停止"
            case .tooMuchOutput: return "输出太多，已停止"
            case .silentExit: return "程序出错（退出码 2）"
            }
        }

        var english: String { error.errorDescription ?? "" }
    }

    static let custom = CustomCommand(name: "lines", type: .run, argv: ["/bin/echo"])

    final class Settings: @unchecked Sendable {
        var config: Config
        init() {
            config = .default
            config.uiLanguage = "zh"
            config.setOrder([Language.chinese, .english])
            config.customCommands = [Issue67Tests.custom, CommandExamples.python]
        }
    }

    static func failing(_ failure: Failure, ran: Locked<[String]>) -> @Sendable (CustomCommand, String) -> AsyncThrowingStream<ConversionUpdate, Error> {
        { command, _ in
            ran.withLock { $0.append(command.name) }
            return AsyncThrowingStream { $0.finish(throwing: failure.error) }
        }
    }

    func host(failing failure: Failure, ran: Locked<[String]>) -> FakeHost {
        let settings = Settings()
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { settings.config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.runProgram = Self.failing(failure, ran: ran)
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    func failed(_ letters: String, _ input: String, in host: FakeHost) -> String? {
        host.composer.setInputMode(.english)
        host.press(FakeHost.at)
        host.type(letters)
        host.press(FakeHost.tab)
        host.type(input)
        host.press(FakeHost.enter)
        _ = host.settle { if case .failed = host.composer.phase { true } else { false } }
        guard case let .failed(message) = host.composer.phase else { return nil }
        return message
    }

    @Test(arguments: Failure.allCases)
    func innerPyFailsInTheInterfaceLanguage(_ failure: Failure) async {
        await withInterfaceLanguage("zh-Hans") {
            let ran = Locked<[String]>(initialState: [])
            let alone = failed("py", "1", in: host(failing: failure, ran: ran))
            #expect(alone == failure.chinese, "on its own: \(alone ?? "no failure")")
            let inside = failed("question", "x @py 1", in: host(failing: failure, ran: ran))
            #expect(ran.withLock { $0.count } == 2, "the code ran both times (\(ran.withLock { $0 }))")
            #expect(inside == "@py：" + failure.chinese, "inside @question's text: \(inside ?? "no failure")")
            #expect(inside?.contains(failure.english) != true, "not in English: \(inside ?? "no failure")")
        }
    }

    @Test(arguments: Failure.allCases)
    func innerJsFailsInTheInterfaceLanguage(_ failure: Failure) async {
        await withInterfaceLanguage("zh-Hans") {
            let ran = Locked<[String]>(initialState: [])
            let alone = failed("js", "1", in: host(failing: failure, ran: ran))
            #expect(alone == failure.chinese, "on its own: \(alone ?? "no failure")")
            let inside = failed("question", "x @js 1", in: host(failing: failure, ran: ran))
            #expect(inside == "@js：" + failure.chinese, "inside @question's text: \(inside ?? "no failure")")
        }
    }

    @Test(arguments: Failure.allCases)
    func innerRunCommandFailsInTheInterfaceLanguage(_ failure: Failure) async {
        await withInterfaceLanguage("zh-Hans") {
            let ran = Locked<[String]>(initialState: [])
            let alone = failed("lines", "1", in: host(failing: failure, ran: ran))
            #expect(alone == failure.chinese, "on its own: \(alone ?? "no failure")")
            let inside = failed("question", "x @lines 1", in: host(failing: failure, ran: ran))
            #expect(inside?.hasPrefix("@lines") == true && inside?.hasSuffix(failure.chinese) == true,
                    "inside @question's text: \(inside ?? "no failure")")
            #expect(inside?.contains(failure.english) != true, "not in English: \(inside ?? "no failure")")
        }
    }

    @Test func theRequestsErrorIsInItsTasksLanguage() async {
        let ran = Locked<[String]>(initialState: [])
        var services = SessionServices()
        services.runProgram = Self.failing(.timedOut, ran: ran)
        let place = SessionTasks.Place(app: nil, terminal: false, pastesInTerminal: false, improveTranslates: false,
                                       pluginLanguage: .chinese)
        let request = SessionTasks.Request(input: "", command: .question,
                                           plan: CommandPlan.make("x @py 1", commands: Command.catalog([CommandExamples.python])))
        func shown(in language: String) async -> String? {
            await UIText.$scopedLanguage.withValue(language) {
                do {
                    for try await _ in SessionTasks.stream(for: request, in: place, services: services) {}
                    return nil
                } catch {
                    return (error as? DescribedError)?.message ?? UIText.describe(error)
                }
            }
        }
        let chinese = await shown(in: "zh-Hans")
        #expect(chinese == "@py：运行超过 10 秒，已停止", "\(chinese ?? "no failure")")
        let english = await shown(in: "en")
        #expect(english == "@py: Stopped after 10 seconds", "\(english ?? "no failure")")
        #expect(ran.withLock { $0.count } == 2)
    }
}
