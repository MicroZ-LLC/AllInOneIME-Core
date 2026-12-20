import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct CommandSuggestionsSessionTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    final class Program: @unchecked Sendable {
        let folder: URL
        let script: URL
        let log: URL

        init(_ body: String) throws {
            folder = TestScratch.temporary("command-suggestions-\(UUID().uuidString)",
                                                                                 isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            script = folder.appendingPathComponent("jira-list")
            log = folder.appendingPathComponent("calls.log")
            let text = """
                #!/bin/sh
                line="$#"; for a in "$@"; do line="$line$(printf '\\037')$a"; done
                printf '%s\\n' "$line" >> '\(log.path)'
                \(body)
                """
            try Data(text.utf8).write(to: script)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        var calls: [[String]] {
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            return text.split(separator: "\n").map { line in Array(line.split(separator: "\u{1F}", omittingEmptySubsequences: false).dropFirst().map(String.init)) }
        }

        func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
    }

    static let tickets = #"""
        if [ $# -eq 0 ]; then
          printf 'JIRA-12\tFix login\thttps://jira.example.com/browse/JIRA-12\n'
          printf 'JIRA-123\tSlow search\thttps://jira.example.com/browse/JIRA-123\n'
          printf 'not a match\tA bad line\n'
          printf 'JIRA-17\tDark mode\n'
        else
          printf 'JIRA-%s9\tFound by query\n' "$1"
        fi
        """#

    static func jira(_ program: Program, _ adjust: (inout CustomCommand) -> Void = { _ in }) -> CustomCommand {
        var command = CustomCommand(name: "jira", type: .suggestions, summary: "Jira issues", argv: [program.script.path],
                                    prefix: "JIRA-")
        adjust(&command)
        return command
    }

    static let key = CompletionSourceKey(command: "jira")

    static let wait: TimeInterval = 15

    @Test func itsListIsWhatTheProgramPrints() async throws {
        try await inEnglish {
            let program = try Program(Self.tickets)
            let world = SuggestionsWorld()
            world.switches.commands = [Self.jira(program)]
            let field = world.field()
            field.type("JIRA-1")
            #expect(field.settle(timeout: Self.wait) { field.rows.count == 3 }, "\(field.rows.map(\.text))")
            #expect(field.rows.map(\.text) == ["JIRA-12", "JIRA-123", "JIRA-17"])
            #expect(field.rows.map(\.comment) == ["Fix login", "Slow search", "Dark mode"])
            #expect(field.footer.contains("Jira issues"), "\(field.footer)")
            #expect(program.calls == [[]], "the list: no argument (\(program.calls))")
            let status = world.lastStatus
            #expect(status?.plugin == CompletionSourceKey.customCommands && status?.source == "jira" && status?.items == 3
                    && status?.error == nil, "Settings: its status (\(String(describing: status)))")
            field.press(SuggestionKeys.tab)
            #expect(field.document == "JIRA-12")
            #expect(world.picks.last == SuggestionPick(plugin: CompletionSourceKey.customCommands, source: "jira", match: "JIRA-12"))
        }
    }

    @Test func aQueryRunsItWithTheTextAfterThePrefix() async throws {
        try await inEnglish {
            let program = try Program(Self.tickets)
            let world = SuggestionsWorld()
            world.switches.commands = [Self.jira(program) {
                $0.query = true
                $0.queryMinChars = 2
            }]
            let field = world.field()
            field.type("JIRA-1")
            #expect(field.settle(timeout: Self.wait) { field.rows.count == 3 }, "\(field.rows.map(\.text))")
            #expect(program.calls == [[]], "1 character: the list only (\(program.calls))")
            field.type("2")
            #expect(field.settle(timeout: Self.wait) { field.rows.map(\.text) == ["JIRA-12", "JIRA-123", "JIRA-129"] }, "\(field.rows.map(\.text))")
            #expect(program.calls == [[], ["12"]], "\(program.calls)")
        }
    }

    @Test func itMayPrintThePluginsJSON() async throws {
        try await inEnglish {
            let program = try Program(#"""
                printf '{"items": [{"match": "JIRA-5", "title": "Five", "variables": {"url": "https://jira.example.com/browse/JIRA-5"}},'
                printf ' {"match": "JIRA 6"}, {"match": "JIRA-50", "title": "Fifty"}]}'
                """#)
            let world = SuggestionsWorld()
            world.switches.commands = [Self.jira(program) { $0.insert = CustomCommand.InsertPreset.titleAndLink.insert }]
            let field = world.field(app: SuggestionsApps.slack)
            field.type("JIRA-5")
            #expect(field.settle(timeout: Self.wait) { field.rows.map(\.text) == ["JIRA-5", "JIRA-50"] }, "\(field.rows.map(\.text))")
            field.press(SuggestionKeys.tab)
            #expect(field.document == "JIRA-5 Five https://jira.example.com/browse/JIRA-5", "\(field.document)")
        }
    }

    @Test func aKeyNeverWaitsForTheProgram() async throws {
        try await inEnglish {
            let program = try Program("sleep 0.6\nprintf 'JIRA-12\\tFix login\\n'")
            let world = SuggestionsWorld()
            world.switches.commands = [Self.jira(program)]
            let field = world.field()
            let clock = ContinuousClock()
            let typed = clock.measure { field.type("JIRA-1") }
            #expect(typed < .milliseconds(400), "\(typed)")
            #expect(field.rows.isEmpty)
            #expect(field.settle(timeout: Self.wait) { field.rows.map(\.text) == ["JIRA-12"] }, "\(field.rows.map(\.text))")
        }
    }

    @Test func theQueryIsOneArgumentNeverThroughAShell() async throws {
        let program = try Program("printf 'JIRA-1\\n'\nenv > \"$0.env.$#\"")
        let pwned = program.path("pwned")
        var command = Self.jira(program) { $0.argv = [program.script.path, "--query", "{input}", "--json"] }
        command.query = true
        let runner = CommandCompletionRunner()
        let token = "x; rm -rf / $(touch \(pwned)) `touch \(pwned)` \"'"
        _ = try await runner.query(token, command)
        _ = try await runner.list(command)
        #expect(program.calls == [["--query", token, "--json"], ["--query", "--json"]], "\(program.calls)")
        #expect(!FileManager.default.fileExists(atPath: pwned), "nothing ran in a shell")
        let environment = try String(contentsOfFile: program.script.path + ".env.3", encoding: .utf8)
        #expect(!environment.contains("rm -rf"), "not in the environment")
        command.argv = [program.script.path, "--project", "WEB"]
        _ = try await runner.query("12", command)
        #expect(program.calls.last == ["--project", "WEB", "12"])
    }

    @Test func aFieldSendsOnlyTheTokenAfterThePrefix() async throws {
        try await inEnglish {
            let program = try Program(Self.tickets + "\nenv > \"$0.env.$#\"")
            let world = SuggestionsWorld()
            world.switches.commands = [Self.jira(program) {
                $0.query = true
                $0.queryMinChars = 3
            }]
            let field = world.field()
            field.type("see JIRA-q7x")
            let written = program.script.path + ".env.1"
            #expect(field.settle(timeout: Self.wait) { FileManager.default.fileExists(atPath: written) }, "\(program.calls)")
            #expect(Set(program.calls) == [[], ["q7x"]] && program.calls.count == 2, "\(program.calls)")
            #expect(field.settle(timeout: Self.wait) { field.rows.map(\.text) == ["JIRA-q7x9"] }, "\(field.rows.map(\.text))")
            let environment = try String(contentsOfFile: written, encoding: .utf8)
            #expect(!environment.contains("q7x") && !environment.contains("see"), "not in the environment")
        }
    }

    @Test func aTimeoutFailsTheListAndBacksOff() async throws {
        try await inEnglish {
            let program = try Program("sleep 5\nprintf 'JIRA-1\\n'")
            let world = SuggestionsWorld()
            world.switches.commands = [Self.jira(program) { $0.timeoutSeconds = 1 }]
            let field = world.field()
            field.type("JIRA-1")
            #expect(field.settle(timeout: Self.wait) { world.lastStatus?.error != nil }, "\(world.statuses.withLock { $0 })")
            #expect(world.lastStatus?.error?.contains("Stopped after 1") == true, "\(String(describing: world.lastStatus))")
            #expect(world.lastStatus?.paused == false && field.rows.isEmpty)
            #expect(program.calls.count == 1)
            field.type(" JIRA-1")
            field.idle(0.5)
            #expect(program.calls.count == 1, "backing off: not run again (\(program.calls.count))")
            field.pause(61)
            #expect(field.settle(timeout: Self.wait) { program.calls.count == 2 }, "a minute later: again (\(program.calls.count))")
        }
    }

    @Test func failuresBackOffThenPause() async throws {
        try await inEnglish {
            let program = try Program("echo 'jira: not logged in' >&2\nexit 3")
            let world = SuggestionsWorld()
            world.switches.commands = [Self.jira(program)]
            let field = world.field()
            field.type("JIRA-1")
            #expect(field.settle(timeout: Self.wait) { program.calls.count == 1 && world.lastStatus?.error != nil }, "\(program.calls.count)")
            #expect(world.lastStatus?.error == "jira: not logged in", "\(String(describing: world.lastStatus))")
            for (failure, wait) in [60.0, 300, 1800, 7200].enumerated() {
                field.pause(wait - 5)
                field.idle(0.2)
                #expect(program.calls.count == failure + 1, "before the back-off ends: not run (\(program.calls.count))")
                field.pause(10)
                #expect(field.settle(timeout: Self.wait) { program.calls.count == failure + 2 && (world.statuses.withLock { $0 }.count >= failure + 2) },
                        "after \(wait) s: run again (\(program.calls.count))")
            }
            #expect(field.settle(timeout: Self.wait) { world.lastStatus?.paused == true }, "the fifth failure pauses it (\(String(describing: world.lastStatus)))")
            #expect(world.store.status(Self.key)?.error == "jira: not logged in")
            field.pause(7300)
            #expect(program.calls.count == 5, "paused: not run (\(program.calls.count))")

            world.switches.refreshes = [CompletionSourceRefresh(plugin: CompletionSourceKey.customCommands, source: "jira",
                                                                requested: world.clock.now)]
            field.host.send(.configChanged)
            #expect(field.settle(timeout: Self.wait) { program.calls.count == 6 }, "Refresh now: run at once (\(program.calls.count))")
        }
    }

    enum Switch: String, CaseIterable, Sendable { case master, app }

    @Test(arguments: Switch.allCases)
    func theSwitchesApply(_ off: Switch) async throws {
        try await inEnglish {
            let program = try Program(Self.tickets)
            let world = SuggestionsWorld()
            world.switches.commands = [Self.jira(program) {
                $0.query = true
                $0.queryMinChars = 1
            }]
            switch off {
            case .master: world.switches.master = false
            case .app: world.switches.apps[SuggestionsApps.editor] = false
            }
            let field = world.field()
            field.type("JIRA-1")
            field.idle(0.5)
            #expect(field.rows.isEmpty && program.calls.allSatisfy(\.isEmpty), "\(off) off: \(field.rows.map(\.text)), \(program.calls)")
            if off == .master { #expect(program.calls.isEmpty, "\(program.calls)") }
            if off == .app {
                let other = world.field(app: "com.apple.TextEdit")
                other.type("JIRA-1")
                #expect(other.settle(timeout: Self.wait) { Set(other.rows.map(\.text)).isSuperset(of: ["JIRA-12", "JIRA-123", "JIRA-17"]) },
                        "\(other.rows.map(\.text))")
            }
        }
    }

    @Test func theMagicKeyWins() async throws {
        try await inEnglish {
            let program = try Program(Self.tickets)
            let world = SuggestionsWorld()
            world.config.commandTrigger = "#"
            let command = Self.jira(program) { $0.prefix = "#J" }
            world.switches.commands = [command]
            #expect(try command.suggestionSource?.get().inactiveReason(world.config) != nil)
            let field = world.field()
            field.type("x #J1")
            field.idle(0.5)
            #expect(!field.rows.contains { $0.text.hasPrefix("JIRA") } && program.calls.isEmpty, "\(program.calls)")
        }
    }

    enum Preset: String, CaseIterable, Sendable { case match, title, titleAndLink }

    @Test(arguments: Preset.allCases)
    func theInsertPresets(_ preset: Preset) async throws {
        try await inEnglish {
            let program = try Program(Self.tickets)
            let world = SuggestionsWorld()
            let insert = CustomCommand.InsertPreset(rawValue: preset.rawValue)!.insert
            world.switches.commands = [Self.jira(program) {
                $0.insert = insert
                $0.minChars = 0
            }]
            let expected: [String: String] = [
                SuggestionsApps.editor: preset == .match ? "JIRA-12" : "JIRA-12 Fix login",
                SuggestionsApps.slack: preset == .match ? "JIRA-12" : preset == .title ? "JIRA-12 Fix login"
                    : "JIRA-12 Fix login https://jira.example.com/browse/JIRA-12",
            ]
            for (app, inserted) in expected {
                let field = world.field(app: app)
                field.type("JIRA-1")
                #expect(field.settle(timeout: Self.wait) { field.rows.count == 3 }, "\(app): \(field.rows.map(\.text))")
                field.press(SuggestionKeys.tab)
                #expect(field.document == inserted, "\(preset) in \(app)")
            }
            let untitled = world.field()
            untitled.type("JIRA-17")
            #expect(untitled.settle(timeout: Self.wait) { untitled.rows.map(\.text) == ["JIRA-17"] } || preset != .match, "\(untitled.rows.map(\.text))")
            let terminal = world.field(app: "com.apple.Terminal", terminal: true)
            terminal.type("JIRA-")
            #expect(terminal.settle(timeout: Self.wait) { terminal.rows.count == 3 }, "\(terminal.rows.map(\.text))")
            #expect(terminal.press(SuggestionKeys.tab))
            #expect(terminal.document == "JIRA-12", "\(preset) in a terminal: the chosen row's match (\(terminal.document))")
            #expect(!terminal.press(SuggestionKeys.tab), "no rows: Tab is the terminal's")
        }
    }

    @Test func inCodeItsRowsAreAPluginsRows() async throws {
        try await inEnglish {
            let program = try Program(Self.tickets)
            let world = SuggestionsWorld()
            world.switches.commands = [Self.jira(program) {
                $0.query = true
                $0.queryMinChars = 2
            }]
            world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
            let field = world.codeField(app: "com.apple.Notes")
            #expect(field.host.composer.coding, "Code")
            field.type("JIRA-1")
            #expect(field.settle(timeout: Self.wait) { field.rows.map(\.text) == ["JIRA-12", "JIRA-123", "JIRA-17"] }, "\(field.rows.map(\.text))")
            #expect(field.host.panel?.highlighted == 0, "the first row chosen")
            #expect(field.press(SuggestionKeys.enter), "Return picks it")
            #expect(field.document == "JIRA-12", "\(field.document.debugDescription)")

            let moved = world.codeField(app: "com.apple.Notes")
            moved.type("JIRA-12")
            #expect(moved.settle(timeout: Self.wait) { moved.rows.map(\.text) == ["JIRA-12", "JIRA-123", "JIRA-129"] }, "\(moved.rows.map(\.text))")
            #expect(moved.host.panel?.highlighted == 1, "\(String(describing: moved.host.panel?.highlighted))")
            #expect(moved.press(SuggestionKeys.down) && moved.host.panel?.highlighted == 2, "↓ moves on")
            #expect(moved.press(SuggestionKeys.enter), "Return picks the row")
            #expect(moved.document == "JIRA-129", "\(moved.document.debugDescription)")
            #expect(program.calls.allSatisfy { $0.isEmpty || $0 == ["12"] } && program.calls.contains(["12"]), "\(program.calls)")
        }
    }

    @Test func itsListIsCachedUntilTheCommandGoes() async throws {
        try await inEnglish {
            let program = try Program(Self.tickets)
            let world = SuggestionsWorld()
            let cache = program.folder.appendingPathComponent("cache", isDirectory: true)
            world.cacheFolder = cache
            world.switches.commands = [Self.jira(program)]
            let field = world.field()
            field.type("JIRA-1")
            #expect(field.settle(timeout: Self.wait) { field.rows.count == 3 })
            let file = cache.appendingPathComponent("custom-commands.jira.json")
            #expect(field.settle(timeout: Self.wait) { FileManager.default.fileExists(atPath: file.path) }, "cached")
            let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
            #expect(permissions?.intValue == 0o600)

            world.switches.commands = []
            field.host.send(.configChanged)
            SuggestionsStore.disk.sync {}
            #expect(field.settle(timeout: Self.wait) { !FileManager.default.fileExists(atPath: file.path) }, "deleted with the command")
        }
    }

    @Test func theCommandItselfIsNoAtCommand() async throws {
        try await inEnglish {
            let program = try Program(Self.tickets)
            func typed(_ commands: [CustomCommand]) -> (document: String, said: String, offered: Bool) {
                let world = SuggestionsWorld()
                world.config.customCommands = commands
                world.switches.commands = commands
                let field = world.field()
                let offered = field.host.session.composer.commands.contains { $0.name == "jira" }
                field.type("@jira")
                field.press(SuggestionKeys.enter)
                field.press(SuggestionKeys.enter)
                field.idle(0.3)
                return (field.document, field.host.noticeAlone ?? field.host.panel?.detail ?? "", offered)
            }
            let command = Self.jira(program)
            let with = typed([command]), without = typed([])
            #expect(!with.offered && with.document == without.document && with.said == without.said,
                    "\(with.document.debugDescription) / \(without.document.debugDescription), said \(with.said.debugDescription)")
            #expect(!with.said.contains("suggestion source"), "\(with)")
            #expect(program.calls.allSatisfy { $0.isEmpty }, "\(program.calls)")
            let world = SuggestionsWorld()
            world.config.customCommands = [command]
            world.switches.commands = [command]
            let field = world.field()
            field.type("JIRA-1")
            #expect(field.settle(timeout: Self.wait) { field.rows.map(\.text) == ["JIRA-12", "JIRA-123", "JIRA-17"] }, "\(field.rows.map(\.text))")
        }
    }
}
