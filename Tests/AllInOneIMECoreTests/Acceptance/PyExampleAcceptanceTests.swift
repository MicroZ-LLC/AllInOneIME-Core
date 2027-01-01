import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct PyExampleAcceptanceTests {
    static let builtins = ["improve", "translate", "question", "agent", "open", "reply", "note", "reminder", "js", "tasks",
                           "settings", "reportissue", "stats", "lockkeyboard"]
    static let unknown = "zzqx"
    static let refusal = "AI is off in this app"

    static let stock = CustomCommand(name: "stock", type: .run, argv: ["stock", "{input}"])
    static let lint = CustomCommand(name: "lint", type: .run, argv: ["lint"], stdin: "{input}")

    static func catalog(_ more: [CustomCommand] = []) -> [Command] { Command.catalog([CommandExamples.python] + more) }

    static func named(_ name: String, in commands: [Command]) throws -> Command {
        try #require(commands.first { $0.name == name }, "no @\(name) in \(commands.map(\.name))")
    }

    static func example(in commands: [Command]) throws -> Command {
        let py = try named("py", in: commands)
        #expect(py.custom == CommandExamples.python && py.kind == .run, "@py isn't the user's own: \(py)")
        return py
    }

    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let pasteKey = KeyEvent(keyCode: 0x09, characters: "v", charactersIgnoringModifiers: "v", modifiers: .command)

    func field(commands: [Command], english: Bool = true, aiOff: Bool = false) -> (Composer, FakeEngine) {
        let engine = FakeEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        c.commands = commands
        c.inputLanguages = [.chinese, .english]
        c.setInputMode(english ? .english : .chinese)
        c.aiAllowed = { !aiOff }
        c.aiRefusal = { aiOff ? Self.refusal : nil }
        return (c, engine)
    }

    func key(_ ch: Character) -> KeyEvent { ch == "@" ? at : ch == " " ? spaceKey : k(String(ch)) }

    func type(_ text: String, _ c: Composer) {
        for ch in text { _ = c.handleKeyDown(key(ch)) }
    }

    func run(_ text: String, _ c: Composer) -> [Composer.Effect] {
        type(text, c)
        return c.handleKeyDown(enterKey).effects
    }

    func paste(_ text: String, into c: Composer) {
        let asked = c.handleKeyDown(pasteKey)
        guard case let .readClipboard(id)? = asked.effects.last else {
            Issue.record("⌘V didn't ask for the clipboard: \(asked)")
            return
        }
        _ = c.pasted(.text(text), id: id)
    }

    func inserted(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { effect in
            switch effect {
            case let .commit(s), let .typeOut(s): return s.isEmpty ? Optional<String>.none : s
            case let .replaceSelection(s, _): return s
            default: return Optional<String>.none
            }
        }
    }

    func notices(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { if case let .notice(s) = $0 { return s } else { return nil } }
    }

    func startsAnything(_ effects: [Composer.Effect]) -> Bool {
        effects.contains { effect in
            switch effect {
            case .startConversion, .startCommand, .startPlan, .startRun, .startScript, .startBackgroundScript, .runInTerminal,
                 .startBackgroundAgent, .launchInTerminal:
                return true
            default:
                return false
            }
        }
    }

    func typeIntoField(_ text: String, _ c: Composer, then finish: KeyEvent)
        -> (field: String, effects: [Composer.Effect], last: Composer.Response) {
        var field = "", effects: [Composer.Effect] = []
        for ch in text {
            let response = c.handleKeyDown(key(ch))
            effects += response.effects
            field += inserted(response.effects).joined()
            if !response.handled { field.append(ch) }
        }
        let last = c.handleKeyDown(finish)
        effects += last.effects
        field += inserted(last.effects).joined()
        return (field + c.draft, effects, last)
    }

    func placeholder(_ text: String, _ name: String) -> String {
        text.replacingOccurrences(of: "(?<![A-Za-z])" + name + "(?![A-Za-z])", with: "NAME", options: .regularExpression)
    }

    func behaviour(_ name: String, _ rest: String, commands: [Command], then finish: KeyEvent)
        -> (field: String, effects: [String], handled: Bool, draft: String, phase: String, panel: Bool) {
        let (c, _) = field(commands: commands)
        let typed = typeIntoField("@" + name + rest, c, then: finish)
        return (placeholder(typed.field, name), typed.last.effects.map { placeholder(String(describing: $0), name) },
                typed.last.handled, placeholder(c.draft, name), placeholder("\(c.phase)", name), c.wantsPanel)
    }

    @Test func n1_theBuiltInsAreTheSpecsListWithoutPy() {
        #expect(Command.builtins.map(\.name).filter { $0 != Addon079.name } == Self.builtins, "\(Command.builtins.map(\.name))")
        #expect(!Command.catalog([]).contains { $0.name == "py" }, "\(Command.catalog([]).map(\.name))")
        #expect(!Command.off.contains { $0.name == "py" })
        #expect(Command.parse("@py 2**100", in: Command.catalog([])) == nil)
        #expect(Command.palette("py", in: Command.catalog([]), usage: CommandUsage(), limit: 100).allSatisfy { $0.name != "py" })
    }

    @Test func n2_aCommandOfTheUsersOwnMayBeNamedPy() throws {
        let own = CustomCommand(name: "py", type: .run, argv: ["python3"])
        #expect(own.isValid)
        #expect(own.problem(among: []) == nil, "\(String(describing: own.problem(among: [])))")
        var config = Config.default
        config.customCommands = [own]
        let renamed = config.freeBuiltinNames(taken: [])
        #expect(renamed.isEmpty, "\(renamed)")
        #expect(config.customCommands.map(\.name) == ["py"])
        let py = try Self.named("py", in: Command.catalog([own]))
        #expect(py.custom == own && py.kind == .run)
        #expect(CommandExamples.python.problem(among: []) == nil)
        _ = try Self.example(in: Self.catalog())
        var both = Config.default
        both.customCommands = [CustomCommand(name: "mypy", type: .run, argv: ["python3"]), CommandExamples.python]
        #expect(both.freeBuiltinNames(taken: []).isEmpty)
        #expect(both.customCommands.map(\.name) == ["mypy", "py"])
    }

    @Test func n3_typedWithoutTheExampleItIsLikeAnUnknownName() {
        let commands = Command.catalog([])
        let (c, _) = field(commands: commands)
        let left = typeIntoField("@py 2**100", c, then: escKey)
        #expect(!startsAnything(left.effects), "\(left.effects)")
        #expect(left.field == "@py 2**100", "\(left.field.debugDescription)")
        for finish in [enterKey, escKey] {
            let seen = behaviour("py", " 2**100", commands: commands, then: finish)
            let control = behaviour(Self.unknown, " 2**100", commands: commands, then: finish)
            #expect(seen.effects == control.effects, "\(seen.effects) vs \(control.effects)")
            #expect(seen.field == control.field && seen.handled == control.handled, "\(seen.field) vs \(control.field)")
            #expect(seen.draft == control.draft && seen.phase == control.phase && seen.panel == control.panel,
                    "\(seen.draft) \(seen.phase) vs \(control.draft) \(control.phase)")
        }
    }

    @Test func n3_insideAnotherCommandsTextItStaysText() throws {
        #expect(CommandPlan.make("x @py 1", commands: Command.catalog([])).inner.isEmpty)
        let plan = CommandPlan.make("总结一下 @py 1+1", commands: Command.catalog([]))
        let control = CommandPlan.make("总结一下 @\(Self.unknown) 1+1", commands: Command.catalog([]))
        #expect(plan.inner.isEmpty && plan.inner == control.inner)
        #expect(plan.input(outputs: []) == "总结一下 @py 1+1")
        let (c, _) = field(commands: Command.catalog([]))
        let effects = run("@improve x @py 1", c)
        #expect(effects.first == .startConversion(input: "x @py 1", id: 1), "\(effects)")
    }

    @Test func n4_theExamplesValues() async throws {
        let py = CommandExamples.python
        #expect(py.name == "py" && py.type == .run)
        #expect(py.argv == ["python3", "-X", "utf8", "-c", CommandExamples.pythonREPL], "\(String(describing: py.argv))")
        #expect(py.stdin == CustomCommand.placeholder)
        #expect(py.ascii == true && py.typesLatin)
        #expect(py.timeout == 10 && py.timeout == CustomCommand.defaultTimeout)
        #expect(py.isValid)
        #expect(py.color == "blue")
        #expect(py.icon == nil)
        #expect(IconToken.custom(py) == IconToken(.run, color: .blue))
        #expect(!CommandExamples.pythonREPL.contains("\n") && !CommandExamples.pythonREPL.contains("\r"))
        #expect(!CommandExamples.pythonREPL.isEmpty)
        let argv = try #require(py.argv)
        let line = CustomCommand.commandLine(argv)
        #expect(CustomCommand.arguments(fromCommandLine: line) == argv, "\(line)")
        let english = await withInterfaceLanguage("en") { CommandExamples.python.summary }
        #expect(english == "Run Python; insert the result", "\(english ?? "none")")
        let chinese = await withInterfaceLanguage("zh-Hans") { CommandExamples.python.summary }
        #expect(chinese == "运行 Python，结果可以直接上屏", "\(chinese ?? "none")")
        #expect(try Self.example(in: Self.catalog()).program == "python3")
    }

    @Test func n5_addedItRunsWithTheEngineInASCII() throws {
        let catalog = Self.catalog()
        let py = try Self.example(in: catalog)
        for aiOff in [false, true] {
            let (c, engine) = field(commands: catalog, english: false, aiOff: aiOff)
            type("@py 23*17", c)
            #expect(c.draft == "@py 23*17", "no AI \(aiOff): \(c.draft.debugDescription)")
            #expect(engine.ascii && c.engineState.isAsciiMode, "no AI \(aiOff)")
            let effects = c.handleKeyDown(enterKey).effects
            #expect(effects.first == .startRun(py, input: "23*17", id: 1), "no AI \(aiOff): \(effects)")
            #expect(!notices(effects).contains(Self.refusal), "no AI \(aiOff): \(effects)")
        }
    }

    @Test(arguments: ["py", "lint"])
    func n6_noCommandListInsideTheTextOfACommandThatRunsCode(_ name: String) throws {
        let catalog = Self.catalog([Self.stock, Self.lint])
        let command = try name == "py" ? Self.example(in: catalog) : Self.named(name, in: catalog)
        #expect(command.runsCode)
        let (c, _) = field(commands: catalog)
        type("@\(name) x = \"@", c)
        #expect(c.draft == "@\(name) x = \"@", "\(c.draft.debugDescription)")
        #expect(c.paletteQuery == nil, "@\(name): the list opened (\(c.paletteMatches.map(\.name)))")
        type("st", c)
        #expect(c.paletteQuery == nil, "@\(name): the list opened (\(c.paletteMatches.map(\.name)))")
        type("ock AAPL\"; x", c)
        let effects = c.handleKeyDown(enterKey).effects
        #expect(effects.first == .startRun(command, input: "x = \"@stock AAPL\"; x", id: 1), "@\(name): \(effects)")
        #expect(!effects.contains { if case .startPlan = $0 { return true } else { return false } }, "@\(name): \(effects)")
    }

    @Test func n6_theListStillOpensInATextThatIsntCode() throws {
        let catalog = Self.catalog([Self.stock])
        let (c, _) = field(commands: catalog)
        type("@question x \"@", c)
        #expect(c.paletteQuery == "", "\(c.draft.debugDescription)")
        #expect(c.paletteMatches.contains { $0.name == "stock" } && c.paletteMatches.contains { $0.name == "py" },
                "\(c.paletteMatches.map(\.name))")
    }

    @Test func n7_pastedItStaysTextAndTheUserIsTold() {
        let (c, _) = field(commands: Self.catalog([Self.stock]))
        type("@improve ", c)
        #expect(c.draft == "@improve ", "\(c.draft.debugDescription)")
        paste("Bonjour @py「print(1)」 merci", into: c)
        let effects = c.handleKeyDown(enterKey).effects
        #expect(effects.first == .startConversion(input: "Bonjour @py「print(1)」 merci", id: 1), "\(effects)")
        #expect(effects.contains(.notice(c.messages.codeNotRun)), "\(effects)")
    }

    @Test func n7_typedItRunsInsideAnotherCommandsText() throws {
        let catalog = Self.catalog()
        let py = try Self.example(in: catalog)
        #expect(CommandPlan.canBeInner(py))
        let plan = CommandPlan.make("x @py 1", commands: catalog)
        #expect(plan.inner.map(\.command) == [py] && plan.inner.map(\.argument) == ["1"], "\(plan.inner)")
        let (c, _) = field(commands: catalog)
        let effects = run("@question x @py 1", c)
        guard case let .startPlan(outer, typed, _)? = effects.first else {
            Issue.record("expected a plan: \(effects)")
            return
        }
        #expect(outer == .question)
        #expect(typed.inner.map(\.command) == [py] && typed.inner.map(\.argument) == ["1"], "\(typed.inner)")
        #expect(!effects.contains(.notice(c.messages.codeNotRun)), "\(effects)")
    }

    final class Settings: @unchecked Sendable {
        var config: Config
        init(_ language: String) {
            config = .default
            config.uiLanguage = language
            config.setOrder([Language.chinese, .english])
            config.customCommands = [CommandExamples.python]
        }
    }

    func host(_ settings: Settings,
              runProgram: @escaping @Sendable (CustomCommand, String) -> AsyncThrowingStream<ConversionUpdate, Error>,
              installed: @escaping @Sendable (String) -> Bool = { _ in true }) -> FakeHost {
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { settings.config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = installed
        services.runProgram = runProgram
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

    @Test(arguments: Issue67Tests.Failure.allCases)
    func n8_aFailureInsideATextIsInTheInterfaceLanguage(_ failure: Issue67Tests.Failure) async {
        await withInterfaceLanguage("zh-Hans") {
            let ran = Locked<[String]>(initialState: [])
            let alone = failed("py", "1", in: host(Settings("zh"), runProgram: Issue67Tests.failing(failure, ran: ran)))
            #expect(alone == failure.chinese, "on its own: \(alone ?? "no failure")")
            let inside = failed("question", "x @py 1",
                                in: host(Settings("zh"), runProgram: Issue67Tests.failing(failure, ran: ran)))
            #expect(ran.withLock { $0 } == ["py", "py"], "the code ran both times (\(ran.withLock { $0 }))")
            #expect(inside == "@py：" + failure.chinese, "inside @question's text: \(inside ?? "no failure")")
            #expect(inside?.contains(failure.english) != true, "not in English: \(inside ?? "no failure")")
        }
    }

    @Test func n8_theRequestsStreamSaysItInTheTasksLanguage() async {
        let ran = Locked<[String]>(initialState: [])
        var services = SessionServices()
        services.runProgram = Issue67Tests.failing(.timedOut, ran: ran)
        let place = SessionTasks.Place(app: nil, terminal: false, pastesInTerminal: false, improveTranslates: false,
                                       pluginLanguage: .chinese)
        let plan = CommandPlan.make("x @py 1", commands: Self.catalog())
        let request = SessionTasks.Request(input: "", command: .question, plan: plan)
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
        let english = await shown(in: "en")
        #expect(english == "@py: Stopped after 10 seconds", "\(english ?? "no failure")")
        let chinese = await shown(in: "zh-Hans")
        #expect(chinese == "@py：运行超过 10 秒，已停止", "\(chinese ?? "no failure")")
        #expect(ran.withLock { $0 } == ["py", "py"])
    }

    @Test func n9_withoutPython3ItIsntOffered() async {
        await withInterfaceLanguage("en") {
            let nothing: @Sendable (CustomCommand, String) -> AsyncThrowingStream<ConversionUpdate, Error> = { _, _ in
                AsyncThrowingStream { $0.finish() }
            }
            let present = host(Settings("en"), runProgram: nothing)
            let offered = { present.composer.commands.contains { $0.name == "py" && $0.custom == CommandExamples.python } }
            #expect(present.settle(until: offered), "\(present.composer.commands.map(\.name))")
            let absent = host(Settings("en"), runProgram: nothing, installed: { $0 != "python3" })
            #expect(absent.settle { !absent.composer.commands.contains { $0.name == "py" } },
                    "\(absent.composer.commands.map(\.name))")
            #expect(absent.composer.commands.contains(.js))
        }
    }

    static let pythonFolder: String? = {
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "") + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        return path.split(separator: ":").map(String.init).first { CommandRunner.isInstalled("python3", path: $0) }
    }()

    func python(_ code: String, in folder: String, timeout: Double = Double(Timing.longSleep)) async -> Result<String, Error> {
        var definition = CommandExamples.python
        definition.timeoutSeconds = timeout
        do {
            var text = ""
            let environment = ["PATH": folder, "HOME": NSHomeDirectory()]
            for try await update in CommandRunner.run(definition, input: code, environment: environment) where update.isFinal {
                text = update.result.versions.first?.text ?? ""
            }
            return .success(text)
        } catch {
            return .failure(error)
        }
    }

    func runError(_ result: Result<String, Error>) -> CommandRunner.RunError? {
        guard case let .failure(error) = result else { return nil }
        return error as? CommandRunner.RunError
    }

    @Test(.enabled(if: PyExampleAcceptanceTests.pythonFolder != nil)) func n10_itIsREPLStyle() async throws {
        let folder = try #require(Self.pythonFolder)
        let cases: [(code: String, result: String)] = [
            ("2**100", "1267650600228229401496703205376"),
            ("'abc'.upper()", "ABC"),
            ("print('a'); 1 + 1", "a\n2"),
            ("x = 5", ""),
            (#"print("  x\n  y")"#, "  x\n  y"),
            ("print（“牛逼”）", "牛逼"),
        ]
        for (code, result) in cases {
            let got = await python(code, in: folder)
            #expect((try? got.get()) == result, "\(code): \(got)")
        }
    }

    @Test(.enabled(if: PyExampleAcceptanceTests.pythonFolder != nil)) func n10_anErrorIsItsLastLine() async throws {
        let folder = try #require(Self.pythonFolder)
        let cases: [(code: String, error: CommandRunner.RunError)] = [
            ("1/0", .failed(status: 1, message: "ZeroDivisionError: division by zero")),
            ("import sys; sys.exit('bad input')", .failed(status: 1, message: "bad input")),
        ]
        for (code, error) in cases {
            let got = await python(code, in: folder)
            #expect(runError(got) == error, "\(code): \(got)")
        }
        guard case let .failed(status, message)? = runError(await python("print(", in: folder)) else {
            Issue.record("print( didn't fail")
            return
        }
        #expect(status == 1 && message.hasPrefix("SyntaxError: ") && !message.contains("\n"), "\(message)")
    }

    @Test(.enabled(if: PyExampleAcceptanceTests.pythonFolder != nil)) func n10_theRunnersLimitsHold() async throws {
        let folder = try #require(Self.pythonFolder)
        let loop = await python("while True: pass", in: folder, timeout: 0.5)
        #expect(runError(loop) == .timedOut(0.5), "\(loop)")
        let much = await python("print('x'*70000)", in: folder)
        #expect(runError(much) == .tooMuchOutput, "\(much)")
    }

    @Test(.enabled(if: PyExampleAcceptanceTests.pythonFolder != nil)) func n10_lookalikeModulesInTheWorkingDirectory() throws {
        let python = try #require(CommandRunner.resolve("python3", path: try #require(Self.pythonFolder)))
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("py-example-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        for name in ["ast", "traceback"] {
            try Data("raise ImportError('not the standard \(name)')\n".utf8)
                .write(to: folder.appendingPathComponent("\(name).py"))
        }
        try Data("VALUE = 42\n".utf8).write(to: folder.appendingPathComponent("helper.py"))
        let example = CommandExamples.python
        let argv = try #require(example.argv)
        let process = Process()
        process.executableURL = python
        process.arguments = Array(argv.dropFirst())
        process.currentDirectoryURL = folder
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        input.fileHandleForWriting.write(Data((example.standardInput(for: "import helper; helper.VALUE + 1") ?? "").utf8))
        try input.fileHandleForWriting.close()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let error = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0 && text.trimmingCharacters(in: .newlines) == "43", "\(text) \(error)")
    }
}

@Suite(.serialized, MemorySecrets())
struct PyExampleSettingsAcceptanceTests {
    @Test(arguments: ["en", "zh-Hans"])
    func n11_aCustomPyIsntMarkedAsABuiltInsName(_ language: String) async throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("py-example-settings-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        var config = Config.default
        config.uiLanguage = language
        config.customCommands = [CommandExamples.python, CustomCommand(name: "js", type: .run, argv: ["node", "-p", "{input}"])]
        try config.write(to: url)
        let plugins = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        let service = SettingsService(store: SettingsStore(configURL: url), platform: .mac, library: plugins)
        let document = await withInterfaceLanguage(language) { service.document() }
        let items = try #require(document.field("commands.custom")?.items)
        let py = try #require(items.first { $0.id == "py" }, "\(items.map(\.id))")
        #expect(py.title == "@py")
        for mark in ["Same name as a built-in command", "和内置命令重名"] {
            #expect(py.detail?.contains(mark) != true, "\(py.detail ?? "")")
        }
        let js = try #require(items.first { $0.id == "js" }, "\(items.map(\.id))")
        let mark = language == "en" ? "Same name as a built-in command" : "和内置命令重名"
        #expect(js.detail?.contains(mark) == true, "\(js.detail ?? "")")
    }
}
