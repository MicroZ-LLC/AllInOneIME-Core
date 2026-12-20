import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Issue44Tests {
    #if os(Windows)
    let environment = ["PATH": WindowsTestTools.gitTools ?? ""]
    #else
    let environment = ["PATH": "/usr/bin:/bin"]
    #endif

    let sh = CustomCommand(name: "sh", type: .run, argv: ["sh", "-c", "{input}"])

    func run(_ command: CustomCommand, _ input: String, environment: [String: String]? = nil) async -> Result<String, Error> {
        do {
            var text = ""
            for try await update in CommandRunner.run(command, input: input, environment: environment ?? self.environment)
            where update.isFinal {
                text = update.result.versions.first?.text ?? ""
            }
            return .success(text)
        } catch {
            return .failure(error)
        }
    }

    @Test func aRunCommandKeepsTheFirstLinesIndentation() async throws {
        let cases: [(script: String, result: String)] = [
            ("printf '  a\\n  b\\n\\n'", "  a\n  b"),
            ("printf '\\ta\\n\\tb\\n'", "\ta\n\tb"),
            ("printf '%4d\\n' 5 50 500", "   5\n  50\n 500"),
            ("printf '    let x = 1\\n    print(x)\\n'", "    let x = 1\n    print(x)"),
            ("printf '   name  age\\n0   ann   31\\n1   bob    4\\n'", "   name  age\n0   ann   31\n1   bob    4"),
            ("printf '  a\\n  b'", "  a\n  b"),
        ]
        for (script, result) in cases {
            let got = await run(sh, script)
            #expect((try? got.get()) == result, "\(script): \(got)")
        }
    }

    @Test func blankLinesFirstLeaveTheIndentationOfTheFirstLineWithText() async throws {
        let text = try await run(sh, "printf '\\n\\n  a\\n  b\\n'").get()
        #expect(String(text.drop { $0.isNewline }) == "  a\n  b", "\(text.debugDescription)")
    }

    @Test func onlyTheTrailingBlankLinesAreDropped() async throws {
        #expect(try await run(sh, "printf '  a\\n\\n  b\\n\\n\\n'").get() == "  a\n\n  b")
        #expect(try await run(sh, "printf 'a\\n'").get() == "a")
        #expect(try await run(sh, "printf '\\n\\n'").get() == "")
    }

    final class Settings: @unchecked Sendable {
        var config: Config
        init() {
            config = .default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
        }
    }

    func host(_ settings: Settings, environment: [String: String]) -> FakeHost {
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { settings.config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.runProgram = { command, input in CommandRunner.run(command, input: input, environment: environment) }
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    func run(_ letters: String, _ input: String, in host: FakeHost, timeout: TimeInterval = 60) -> Bool {
        host.press(FakeHost.at)
        host.type(letters)
        host.press(FakeHost.tab)
        host.composer.setInputMode(.english)
        host.type(input)
        host.press(FakeHost.enter)
        return host.settle(timeout: timeout) { host.composer.phase == .choosing }
    }

    @Test func aRunCommandsOutputGoesInIndented() async throws {
        await withInterfaceLanguage("en") {
            let settings = Settings()
            settings.config.customCommands = [CustomCommand(name: "table", type: .run, argv: ["sh", "-c", "printf '  a\\n  b\\n\\n'"])]
            let host = host(settings, environment: environment)
            #expect(run("table", "x", in: host), "\(host.composer.phase)")
            #expect(host.composer.choices.contains { $0.text == "  a\n  b" }, "\(host.composer.choices.map(\.text))")
            host.press(FakeHost.enter)
            #expect(host.document == "  a\n  b" && host.marked.isEmpty, "\(host.document.debugDescription)")
        }
    }

    static let pythonFolder: String? = {
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "") + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        return path.split(separator: ":").map(String.init).first { CommandRunner.isInstalled("python3", path: $0) }
    }()

    func python(_ code: String, in folder: String) async -> Result<String, Error> {
        var definition = CommandExamples.python
        definition.timeoutSeconds = Double(Timing.longSleep)
        return await run(definition, code, environment: ["PATH": folder, "HOME": NSHomeDirectory()])
    }

    @Test(.enabled(if: Issue44Tests.pythonFolder != nil)) func pythonKeepsTheFirstLinesIndentation() async throws {
        let folder = try #require(Self.pythonFolder)
        let cases: [(code: String, result: String)] = [
            (#"print("  x\n  y")"#, "  x\n  y"),
            (#"print("\tx\n\ty")"#, "\tx\n\ty"),
            (#"for n in (5, 50, 500): print(f"{n:>4}")"#, "   5\n  50\n 500"),
            (#""   name  age\n0   ann   31""#, "   name  age\n0   ann   31"),
            (#"print("  x\n\n")"#, "  x"),
        ]
        for (code, result) in cases {
            let got = await python(code, in: folder)
            #expect((try? got.get()) == result, "\(code): \(got)")
        }
    }

    @Test(.enabled(if: Issue44Tests.pythonFolder != nil)) func pythonsOutputGoesInIndented() async throws {
        let folder = try #require(Self.pythonFolder)
        await withInterfaceLanguage("en") {
            let settings = Settings()
            settings.config.customCommands = [CommandExamples.python]
            let host = host(settings, environment: ["PATH": folder, "HOME": NSHomeDirectory()])
            #expect(run("py", #"print("  x\n  y")"#, in: host), "\(host.composer.phase)")
            #expect(host.composer.choices.contains { $0.text == "  x\n  y" }, "\(host.composer.choices.map(\.text))")
            host.press(FakeHost.enter)
            #expect(host.document == "  x\n  y" && host.marked.isEmpty, "\(host.document.debugDescription)")
        }
    }

    #if !os(Windows)
    @Test func aScriptExtensionsTextKeepsTheFirstLinesIndentation() async throws {
        let folder = ScriptFolder()
        folder.add("table.sh", script(["output show", "input none"], "printf '  step 1\\n'; sleep 0.5; printf '  step 2\\n\\n'"))
        let command = try #require(folder.load().commands.first)
        var updates: [CommandRunner.ScriptUpdate] = []
        for try await update in CommandRunner.run(command, arguments: [], environment: ["PATH": "/usr/bin:/bin"]) {
            updates.append(update)
        }
        let partial = updates.filter { !$0.isFinal }.map(\.text)
        #expect(partial.first?.hasPrefix("  step 1") == true, "\(partial)")
        #expect(updates.last?.isFinal == true && updates.last?.text == "  step 1\n  step 2", "\(updates.map(\.text))")
    }
    #endif
}
