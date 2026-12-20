import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Issue56Tests {
    #if os(Windows)
    let environment = ["PATH": WindowsTestTools.gitTools ?? ""]
    #else
    let environment = ["PATH": "/usr/bin:/bin"]
    #endif

    let sh = CustomCommand(name: "sh", type: .run, argv: ["sh", "-c", "{input}"])

    static let wc = CustomCommand(name: "wc", type: .run, argv: ["sh", "-c", "printf '%8d\\n' 17"])

    func run(_ command: CustomCommand, _ input: String) async -> Result<String, Error> {
        do {
            var text = ""
            for try await update in CommandRunner.run(command, input: input, environment: environment) where update.isFinal {
                text = update.result.versions.first?.text ?? ""
            }
            return .success(text)
        } catch {
            return .failure(error)
        }
    }

    @Test func oneLineComesWithoutItsPadding() async throws {
        let cases: [(script: String, result: String)] = [
            ("printf '%8d\\n' 17", "17"),
            ("printf '%5d' 42", "42"),
            ("printf '\\t17\\n'", "17"),
            ("printf '   4.0K\\t.\\n'", "4.0K\t."),
            ("printf '\\n\\n  17  \\n\\n'", "17"),
        ]
        for (script, result) in cases {
            let got = await run(sh, script)
            #expect((try? got.get()) == result, "\(script): \(got)")
        }
    }

    @Test func wcsCountIsJustTheNumber() async throws {
        let got = await run(sh, "printf 'one two three' | wc -w")
        #expect((try? got.get()) == "3", "\(got)")
    }

    final class Settings: @unchecked Sendable {
        var config: Config
        init() {
            config = .default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
        }
    }

    func host(_ settings: Settings) -> FakeHost {
        let engine = FakeEngine()
        let environment = self.environment
        var services = SessionServices(loadSettings: { settings.config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.runProgram = { command, input in CommandRunner.run(command, input: input, environment: environment) }
        services.converter = Converter(client: BedrockClient(session: RAStubProtocol.session()), loadConfig: { settings.config },
                                       loadKey: { _, _ in "sk-test" }, loadJargon: { _ in [] })
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    func run(_ letters: String, _ input: String, in host: FakeHost, timeout: TimeInterval = 60) -> Bool {
        host.composer.setInputMode(.english)
        host.press(FakeHost.at)
        host.type(letters)
        host.press(FakeHost.tab)
        host.type(input)
        host.press(FakeHost.enter)
        return host.settle(timeout: timeout) { host.composer.phase == .choosing }
    }

    @Test func aRunCommandsOneValueGoesInWithoutItsPadding() async throws {
        await withInterfaceLanguage("en") {
            let settings = Settings()
            settings.config.customCommands = [Self.wc]
            let host = host(settings)
            #expect(run("wc", "x", in: host), "\(host.composer.phase)")
            #expect(host.composer.choices.contains { $0.text == "17" }, "\(host.composer.choices.map(\.text))")
            host.press(FakeHost.enter)
            #expect(host.document == "17" && host.marked.isEmpty, "\(host.document.debugDescription)")
        }
    }

    @Test func aCommandsOneValueGoesInTheQuestionWithoutItsPadding() async throws {
        try await withInterfaceLanguage("en") {
            let settings = Settings()
            let apiHost = "issue56-\(UUID().uuidString.lowercased()).test"
            settings.config.provider = .anthropic
            settings.config.anthropic.baseURL = "https://\(apiHost)"
            settings.config.anthropic.model = "claude-test"
            settings.config.rewriteStyles = []
            settings.config.customCommands = [Self.wc]
            RAStubProtocol.enqueue(apiHost, .answer("About a paragraph."))
            let host = host(settings)
            #expect(run("question", "how long is @wc x", in: host), "\(host.composer.phase)")
            let asked = try RAStubProtocol.bodies(apiHost).map(TCA.Sent.init).last?.last ?? ""
            #expect(asked.contains("how long is 17"), "\(asked.debugDescription)")
        }
    }
}
