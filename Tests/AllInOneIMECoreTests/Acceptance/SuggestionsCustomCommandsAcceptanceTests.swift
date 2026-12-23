import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsCustomCommandsAcceptanceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static let wait: TimeInterval = FakeHost.patience

    final class UserProgram: @unchecked Sendable {
        let folder: URL
        let script: URL

        init(_ body: String, name: String = "jira-list") throws {
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("custom-suggestions-acceptance-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            script = folder.appendingPathComponent(name)
            try writeScript(at: script)
            try setBody(body)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func writeScript(at url: URL) throws {
            let text = """
                #!/bin/sh
                dir='\(folder.path)'
                line="$#"; for a in "$@"; do line="$line$(printf '\\037')$a"; done
                printf '%s\\n' "$line" >> "$dir/calls.log"
                . "$dir/body.sh"

                """
            try Data(text.utf8).write(to: url, options: .atomic)
            try RunnableFile.make(url)
        }

        func setBody(_ body: String) throws {
            try Data((body + "\n").utf8).write(to: folder.appendingPathComponent("body.sh"), options: .atomic)
        }

        func write(_ name: String, _ text: String) throws {
            try Data(text.utf8).write(to: folder.appendingPathComponent(name), options: .atomic)
        }

        func path(_ name: String) -> String { folder.appendingPathComponent(name).path }

        var calls: [[String]] {
            let text = (try? String(contentsOf: folder.appendingPathComponent("calls.log"), encoding: .utf8)) ?? ""
            return text.split(separator: "\n").map { line in
                Array(line.split(separator: "\u{1F}", omittingEmptySubsequences: false).dropFirst().map(String.init))
            }
        }

        func files(startingWith prefix: String) -> [URL] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            return names.filter { $0.hasPrefix(prefix) }.sorted().map { folder.appendingPathComponent($0) }
        }
    }

    static let listLines = [
        "JIRA-4011\tFix login\thttps://jira.example.com/browse/JIRA-4011",
        "JIRA-4012\tSlow search\thttps://jira.example.com/browse/JIRA-4012",
        "JIRA 4013\tA space in the match",
        "\tNo match at all",
        "JIRA-4014;rm\tA semicolon in the match",
        "JIRA-4077-and-a-match-far-too-long-for-a-row-of-sixty-four-characters\tToo long",
        "JIRA-433\tDark mode",
        "",
        "JIRA-\u{200B}58",
        "JIRA-5913\tCrash\u{202E} on start\thttps://jira.example.com/browse/JIRA-5913",
    ].joined(separator: "\n") + "\n"

    static let matches = ["JIRA-4011", "JIRA-4012", "JIRA-4013", "JIRA-4014", "JIRA-433", "JIRA-58", "JIRA-5913", "JIRA-4099",
                          "JIRA-1239"]

    static let listJSON = #"""
        {"items": [
          {"match": "JIRA-4011", "title": "Fix login", "subtitle": "In progress", "arg": "JIRA-4011 (login)",
           "variables": {"url": "https://jira.example.com/browse/JIRA-4011"}},
          {"match": "JIRA 4012", "title": "A space in the match"},
          {"title": "No match at all"},
          "not an item",
          {"match": "JIRA-433", "title": "Dark mode"}
        ]}
        """#

    static let printsTheList = #"cat "$dir/list.tsv""#

    static func jiraJSON(_ program: UserProgram?, _ fields: [String: String] = [:], without: Set<String> = []) -> String {
        var all: [(String, String)] = [
            ("name", #""jira""#), ("type", #""suggestions""#), ("summary", #""Jira issues""#),
            ("prefix", #""JIRA-""#), ("minChars", "1"), ("compare", #""prefix""#),
            ("argv", program.map { "[" + quoted($0.script.path) + "]" } ?? #"["/Users/me/bin/jira-list"]"#),
            ("timeoutSeconds", "10"), ("refresh", #""1h""#),
            ("query", "false"), ("queryMinChars", "3"),
            ("insert", #"{ "default": ["{arg} {title}", "{arg}"], "chat": ["{arg} {title} {url}", "{arg}"], "terminal": "{match}" }"#),
        ]
        for (key, value) in fields where !all.contains(where: { $0.0 == key }) { all.append((key, value)) }
        all = all.map { key, value in (key, fields[key] ?? value) }.filter { !without.contains($0.0) }
        return "{ " + all.map { "\"\($0.0)\": \($0.1)" }.joined(separator: ", ") + " }"
    }

    static func command(_ json: String) throws -> CustomCommand {
        try JSONDecoder().decode(CustomCommand.self, from: Data(json.utf8))
    }

    static func jira(_ program: UserProgram, _ fields: [String: String] = [:], without: Set<String> = []) throws -> CustomCommand {
        try command(jiraJSON(program, fields, without: without))
    }

    static func quoted(_ text: String) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: [text], options: [.withoutEscapingSlashes]), as: UTF8.self)
            .dropFirst().dropLast().description
    }

    static func world(_ commands: CustomCommand...) -> SuggestionsWorld {
        let world = SuggestionsWorld()
        world.config.customCommands = commands
        world.switches = world.config.suggestionsSettings()
        return world
    }

    static func setCommands(_ commands: [CustomCommand], in world: SuggestionsWorld, field: SuggestionsField) {
        world.config.customCommands = commands
        world.switches.commands = world.config.suggestionsSettings().commands
        field.host.send(.configChanged)
    }

    static let key = CompletionSourceKey(command: "jira")

    static func inserted(_ field: SuggestionsField, since from: Int) -> [String] {
        field.host.outputs.dropFirst(from).compactMap { output -> String? in
            switch output {
            case let .commit(text), let .commitAfterKey(text), let .typeOut(text): return text
            case let .replace(text, _): return text
            default: return nil
            }
        }
    }

    @Test func theSpecsCommandIsReadFromConfigJSON() throws {
        let command = try Self.command(Self.jiraJSON(nil))
        #expect(command.type == .suggestions && command.name == "jira" && command.argv == ["/Users/me/bin/jira-list"])
        let source = try #require(try command.suggestionSource?.get(), "\(String(describing: command.suggestionSource))")
        #expect(source.prefix == "JIRA-" && source.minChars == 1 && source.compare == .prefix && source.list
                && source.refresh == 3600 && !source.query && source.queryMinChars == 3, "\(source)")
        #expect(source.title.en == "Jira issues", "\(source.title)")
        #expect(source.insert == CompletionInsert(default: .templates(["{arg} {title}", "{arg}"]),
                                                  chat: .templates(["{arg} {title} {url}", "{arg}"]),
                                                  terminal: .templates(["{match}"])), "\(source.insert)")
        #expect(command.timeout == 10)

        let bare = try Self.command(#"{ "name": "jira", "type": "suggestions", "prefix": "JIRA-", "argv": ["jira-list"] }"#)
        let defaults = try #require(try bare.suggestionSource?.get(), "\(String(describing: bare.suggestionSource))")
        #expect(defaults.minChars == 1 && defaults.compare == .prefix && defaults.refresh == 3600 && !defaults.query
                && defaults.queryMinChars == 3 && defaults.insert == .standard, "\(defaults)")
        #expect(bare.timeout == CustomCommand.defaultTimeout)

        let queried = try Self.command(Self.jiraJSON(nil, ["query": "true", "queryMinChars": "2", "refresh": #""15m""#,
                                                            "minChars": "2", "compare": #""exact""#]))
        let read = try #require(try queried.suggestionSource?.get())
        #expect(read.query && read.queryMinChars == 2 && read.refresh == 900 && read.minChars == 2 && read.compare == .exact, "\(read)")
    }

    @Test func refusedCommandsSayWhyAndTheRestOfTheConfigLoads() async throws {
        try await inEnglish {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("custom-suggestions-config-\(UUID().uuidString)",
                                                                                     isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appendingPathComponent("config.json")
            let json = """
                { "uiLanguage": "en", "commandTrigger": "#", "suggestions": true,
                  "customCommands": [
                    \(Self.jiraJSON(nil)),
                    { "name": "noprefix", "type": "suggestions", "summary": "No prefix", "argv": ["/bin/echo"] },
                    { "name": "magic", "type": "suggestions", "summary": "The magic key", "prefix": "#J", "argv": ["/bin/echo"] },
                    { "name": "template", "type": "suggestions", "prefix": "TPL-", "argv": ["/bin/echo"],
                      "insert": { "default": "{arg", "chat": "{arg} {url}" } },
                    { "name": "slow", "type": "suggestions", "prefix": "SLOW-", "argv": ["/bin/echo"], "timeoutSeconds": 21 },
                    { "name": "often", "type": "suggestions", "prefix": "OFT-", "argv": ["/bin/echo"], "refresh": "1m" },
                    { "name": "python", "type": "run", "summary": "Python", "argv": ["python3", "-c", "{input}"] }
                  ] }
                """
            try Data(json.utf8).write(to: file)
            let config = try Config.load(from: file)
            #expect(config.commandTrigger == "#" && config.uiLanguage == "en" && config.suggestions == true)
            #expect(config.customCommands.map(\.name) == ["jira", "noprefix", "magic", "template", "slow", "often", "python"],
                    "every command kept: \(config.customCommands.map(\.name))")
            let named = Dictionary(config.customCommands.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
            #expect(named["python"]?.type == .run && named["python"]?.isValid == true, "the run command loads")

            let jira = try #require(named["jira"])
            let source = try #require(try jira.suggestionSource?.get())
            #expect(source.inactiveReason(config) == nil)
            #expect(jira.suggestionsState(config, status: nil)?.problem == false)

            func reason(_ name: String) -> String? {
                guard let command = named[name] else { return nil }
                switch command.suggestionSource {
                case let .failure(refusal)?: return refusal.reason
                case let .success(source)?: return source.inactiveReason(config)
                case nil: return nil
                }
            }
            let refused = ["noprefix", "magic", "template", "slow", "often"]
            var reasons: [String] = []
            for name in refused {
                let why = reason(name)
                #expect(why?.isEmpty == false, "\(name): refused with a reason (\(why ?? "used"))")
                reasons.append(why ?? "")
                let shown = named[name]?.suggestionsState(config, status: nil)
                #expect(shown?.problem == true && shown?.text.isEmpty == false,
                        "\(name): Settings says why it isn't used (\(String(describing: shown)))")
            }
            #expect(Set(reasons).count == refused.count, "each its own reason: \(reasons)")
            #expect(reason("noprefix")?.localizedCaseInsensitiveContains("prefix") == true, "\(reason("noprefix") ?? "")")
            #expect(reason("slow")?.contains("20") == true, "\(reason("slow") ?? "")")
            #expect(reason("template")?.localizedCaseInsensitiveContains("insert") == true
                    || reason("template")?.localizedCaseInsensitiveContains("template") == true, "\(reason("template") ?? "")")
            #expect(reason("often")?.localizedCaseInsensitiveContains("refresh") == true, "\(reason("often") ?? "")")

            let twenty = try Self.command(Self.jiraJSON(nil, ["timeoutSeconds": "20"]))
            #expect((try? twenty.suggestionSource?.get()) != nil, "timeoutSeconds 20: used")
        }
    }

    @Test func refusedCommandsNeverRun() async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines + "TPL-1\tTemplate\nSLOW-1\tSlow\nOFT-1\tOften\n#J1\tMagic\n1234\tNo prefix\n")
            let path = Self.quoted(program.script.path)
            let commands = try [
                Self.jira(program, ["argv": "[\(path), \"--from=jira\"]"]),
                Self.command(#"{ "name": "noprefix", "type": "suggestions", "argv": [\#(path), "--from=noprefix"], "compare": "exact" }"#),
                Self.command(##"{ "name": "magic", "type": "suggestions", "prefix": "#J", "argv": [\##(path), "--from=magic"] }"##),
                Self.command(#"{ "name": "template", "type": "suggestions", "prefix": "TPL-", "argv": [\#(path), "--from=template"], "insert": { "default": "{arg" } }"#),
                Self.command(#"{ "name": "slow", "type": "suggestions", "prefix": "SLOW-", "argv": [\#(path), "--from=slow"], "timeoutSeconds": 21 }"#),
                Self.command(#"{ "name": "often", "type": "suggestions", "prefix": "OFT-", "argv": [\#(path), "--from=often"], "refresh": "1m" }"#),
            ]
            let world = SuggestionsWorld()
            world.config.commandTrigger = "#"
            defer { UIText.commandTrigger = "@" }
            world.config.customCommands = commands
            world.switches = world.config.suggestionsSettings()
            let field = world.field()
            field.type("JIRA-4")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-4011", "JIRA-4012", "JIRA-433"] },
                    "the good one: \(field.rows.map(\.text))")
            for typed in [" TPL-1", " SLOW-1", " OFT-1", " 1234"] {
                field.type(typed)
                field.idle(0.3)
                #expect(field.rows.isEmpty, "\(typed): \(field.rows.map(\.text))")
            }
            field.idle(0.5)
            #expect(program.calls.allSatisfy { $0 == ["--from=jira"] } && !program.calls.isEmpty,
                    "only the good one ran: \(program.calls)")
        }
    }

    @Test func aValueOfTheWrongKindIsRefusedAlone() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("custom-suggestions-config-\(UUID().uuidString)",
                                                                                 isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("config.json")
        let json = """
            { "uiLanguage": "en",
              "customCommands": [
                \(Self.jiraJSON(nil)),
                { "name": "wrong", "type": "suggestions", "prefix": "W-", "argv": ["/bin/echo"], "minChars": "two" },
                { "name": "python", "type": "run", "argv": ["python3", "-c", "{input}"] }
              ] }
            """
        try Data(json.utf8).write(to: file)
        let config = try #require(try? Config.load(from: file), "config.json with one wrong value still loads")
        #expect(config.uiLanguage == "en")
        #expect(config.customCommands.contains { $0.name == "jira" } && config.customCommands.contains { $0.name == "python" },
                "\(config.customCommands.map(\.name))")
        if let wrong = config.customCommands.first(where: { $0.name == "wrong" }) {
            #expect((try? wrong.suggestionSource?.get()) == nil, "not a source")
        }
    }

    @Test func linesAreMatchTitleAndURL() async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            let world = Self.world(try Self.jira(program, ["insert": #"{ "default": ["{arg} ({title}) <{url}>", "{arg} ({title})", "{arg}"] }"#]))
            #expect(world.switches.enabled.isEmpty)
            let field = world.field()
            field.type("JIRA-4")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-4011", "JIRA-4012", "JIRA-433"] },
                    "in the order printed, bad lines dropped: \(field.rows.map { $0.text + " · " + $0.comment })")
            for (row, title) in zip(field.rows, ["Fix login", "Slow search", "Dark mode"]) {
                #expect((row.text + " " + row.comment).contains(title), "the row shows its title: \(row.text) · \(row.comment)")
            }
            #expect(field.footer.contains("Jira issues"), "its summary is the source's title: \(field.footer)")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "JIRA-4011 (Fix login) <https://jira.example.com/browse/JIRA-4011>", "\(field.document)")

            let expected = [("JIRA-43", "JIRA-433 (Dark mode)"), ("JIRA-5", "JIRA-58"),
                            ("JIRA-59", "JIRA-5913 (Crash on start) <https://jira.example.com/browse/JIRA-5913>")]
            for (typed, inserted) in expected {
                let other = world.field()
                other.type(typed)
                #expect(other.settle(timeout: Self.wait) { !other.rows.isEmpty }, "\(typed)")
                if typed == "JIRA-5" {
                    #expect(other.shown(Self.matches) == ["JIRA-58", "JIRA-5913"], "the zero-width space taken out: \(other.rows.map(\.text))")
                }
                if typed == "JIRA-59" {
                    #expect(other.rows.allSatisfy { !($0.text + $0.comment).contains("\u{202E}") }, "no bidi control shown")
                }
                #expect(other.press(SuggestionKeys.tab))
                #expect(other.document == inserted, "\(typed): \(other.document)")
            }
            #expect(program.calls == [[]], "its list: run once, with no input (\(program.calls))")
        }
    }

    @Test func jsonIsThePluginsItems() async throws {
        try await inEnglish {
            let program = try UserProgram(#"cat "$dir/list.json""#)
            try program.write("list.json", Self.listJSON)
            let world = Self.world(try Self.jira(program, ["insert": #"{ "default": "{arg}", "chat": ["{arg} {url}", "{arg}"] }"#]))
            let field = world.field()
            field.type("JIRA-4")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-4011", "JIRA-433"] },
                    "\(field.rows.map { $0.text + " · " + $0.comment })")
            #expect(field.rows.first.map { ($0.text + " " + $0.comment).contains("Fix login") } == true)
            field.type("0")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-4011"] })
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "JIRA-4011 (login)", "its arg: \(field.document)")

            let chat = world.field(app: SuggestionsApps.slack)
            chat.type("JIRA-40")
            #expect(chat.settle(timeout: Self.wait) { chat.shown(Self.matches) == ["JIRA-4011"] })
            #expect(chat.press(SuggestionKeys.tab))
            #expect(chat.document == "JIRA-4011 (login) https://jira.example.com/browse/JIRA-4011", "\(chat.document)")
            let noURL = world.field(app: SuggestionsApps.slack)
            noURL.type("JIRA-43")
            #expect(noURL.settle(timeout: Self.wait) { noURL.shown(Self.matches) == ["JIRA-433"] })
            #expect(noURL.press(SuggestionKeys.tab))
            #expect(noURL.document == "JIRA-433", "no url: the next template (\(noURL.document))")
        }
    }

    @Test func aProgramWithoutASlashIsFoundOnThePath() async throws {
        try await inEnglish {
            let name = "jira-list-\(UUID().uuidString.prefix(8).lowercased())"
            let program = try UserProgram(Self.printsTheList, name: name)
            try program.write("list.tsv", Self.listLines)
            let world = Self.world(try Self.jira(program, ["argv": "[\(Self.quoted(name))]"]))
            let path = ["PATH": program.folder.path + ":/usr/bin:/bin"]
            let field = world.field { $0.suggestions.commandRuntime = CommandCompletionRunner(environment: path) }
            field.type("JIRA-4")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-4011", "JIRA-4012", "JIRA-433"] },
                    "found on the PATH: \(field.rows.map(\.text))")

            let elsewhere = Self.world(try Self.jira(program, ["argv": #"["jira-list-not-on-this-mac"]"#]))
            let missing = elsewhere.field { $0.suggestions.commandRuntime = CommandCompletionRunner(environment: path) }
            missing.type("JIRA-4")
            #expect(missing.settle(timeout: Self.wait) { elsewhere.lastStatus?.error?.isEmpty == false },
                    "not found: its error (\(String(describing: elsewhere.lastStatus)))")
            #expect(missing.rows.isEmpty)
        }
    }

    enum ArgvStyle: String, CaseIterable, Sendable {
        case placed
        case appended
    }

    @Test(arguments: ArgvStyle.allCases)
    func aQuerySendsTheTextAfterThePrefixAsOneArgument(_ style: ArgvStyle) async throws {
        try await inEnglish {
            let program = try UserProgram(#"""
                cat "$dir/list.tsv"
                for a in "$@"; do case "$a" in --*) ;; *) printf 'JIRA-%s9\tFound by query\n' "$a" ;; esac; done
                """#)
            try program.write("list.tsv", Self.listLines)
            let path = Self.quoted(program.script.path)
            let argv = style == .placed ? "[\(path), \"--search\", \"{input}\", \"--json\"]" : "[\(path), \"--json\"]"
            let world = Self.world(try Self.jira(program, ["argv": argv, "query": "true", "queryMinChars": "3"]))
            let field = world.field()
            field.type("JIRA-12")
            field.idle(0.8)
            #expect(program.calls.allSatisfy { !$0.contains("1") && !$0.contains("12") }, "under 3 characters: no query (\(program.calls))")
            field.type("3")
            let expected = style == .placed ? ["--search", "123", "--json"] : ["--json", "123"]
            #expect(field.settle(timeout: Self.wait) { program.calls.contains(expected) }, "\(style): \(program.calls)")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches).contains("JIRA-1239") }, "its answer: \(field.rows.map(\.text))")
            let lists = program.calls.filter { $0 != expected }
            #expect(!lists.isEmpty && lists.allSatisfy { call in !call.contains { $0.contains("123") || $0.contains("{input}") } },
                    "the list: no input (\(lists))")
        }
    }

    @Test func shellCharactersInTheQueryAreTextNeverRun() async throws {
        let program = try UserProgram(Self.printsTheList)
        try program.write("list.tsv", Self.listLines)
        let pwned = (1...4).map { program.path("pwned-\($0)") }
        let texts = ["12; touch \(pwned[0])", "$(touch \(pwned[1]))", "`touch \(pwned[2])`", "12 && touch \(pwned[3]) # x",
                     "$(id)", "a#b"]
        let path = Self.quoted(program.script.path)
        let runner = CommandCompletionRunner()
        for argv in ["[\(path)]", "[\(path), \"--q={input}\"]"] {
            let command = try Self.jira(program, ["argv": argv, "query": "true"])
            for text in texts {
                _ = try await runner.query(text, command)
                let expected = argv.contains("{input}") ? ["--q=" + text] : [text]
                #expect(program.calls.last == expected, "\(text): \(String(describing: program.calls.last))")
            }
        }
        for file in pwned { #expect(!FileManager.default.fileExists(atPath: file), "nothing ran: \(file)") }

        try await inEnglish {
            let world = Self.world(try Self.jira(program, ["query": "true", "queryMinChars": "2"]))
            let field = world.field()
            field.type("JIRA-12")
            #expect(field.settle(timeout: Self.wait) { program.calls.contains(["12"]) }, "\(program.calls)")
            field.type("; touch x")
            field.idle(0.5)
            field.type(" JIRA-34")
            #expect(field.settle(timeout: Self.wait) { program.calls.contains(["34"]) }, "\(program.calls)")
            field.type("$(id)")
            field.idle(0.5)
            field.type(" JIRA-a#b.c@d")
            #expect(field.settle(timeout: Self.wait) { program.calls.contains(["a#b.c@d"]) }, "\(program.calls)")
            field.idle(0.5)
            let queries = program.calls.suffix(from: 2 * texts.count).filter { !$0.isEmpty }
            #expect(queries.allSatisfy { $0.count == 1 && (["12", "34"].contains($0[0]) || "a#b.c@d".hasPrefix($0[0])) },
                    "the token after the prefix only: \(queries)")
        }
    }

    @Test func nothingElseOfTheFieldReachesTheProgram() async throws {
        try await inEnglish {
            let program = try UserProgram(#"""
                cat > "$dir/stdin.$$"
                env > "$dir/.$$" && mv "$dir/.$$" "$dir/env.$$"
                cat "$dir/list.tsv"
                """#)
            try program.write("list.tsv", Self.listLines)
            let world = Self.world(try Self.jira(program, ["query": "true", "queryMinChars": "4"]))
            let field = world.field()
            field.type("zebrafish ")
            field.type("JIRA-q7zx")
            #expect(field.settle(timeout: Self.wait) { program.calls.contains(["q7zx"]) }, "\(program.calls)")
            field.idle(0.5)
            #expect(Set(program.calls).isSubset(of: [[], ["q7zx"]]), "\(program.calls)")
            let inputs = program.files(startingWith: "stdin.")
            #expect(inputs.count == program.calls.count, "\(inputs.map(\.lastPathComponent))")
            for file in inputs {
                #expect((try? Data(contentsOf: file))?.isEmpty == true, "nothing on standard input: \(file.lastPathComponent)")
            }
            let environments = program.files(startingWith: "env.")
            #expect(!environments.isEmpty)
            for file in environments {
                let environment = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                #expect(!environment.contains("zebrafish") && !environment.contains("q7zx"),
                        "not in its environment: \(file.lastPathComponent)")
            }
        }
    }

    enum Insert: String, CaseIterable, Sendable {
        case match
        case title
        case titleAndLink
    }

    @Test(arguments: Insert.allCases)
    func theInsertChoicesPerClassOfApp(_ choice: Insert) async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            var command = try Self.jira(program, without: ["insert"])
            command.insert = CustomCommand.InsertPreset(rawValue: choice.rawValue)?.insert
            #expect(CustomCommand.InsertPreset(rawValue: choice.rawValue) != nil)
            let world = Self.world(command)
            let link = "https://jira.example.com/browse/JIRA-5913"
            let expected: [(app: String, terminal: Bool, inserted: String)] = [
                (SuggestionsApps.editor, false, choice == .match ? "JIRA-5913" : "JIRA-5913 Crash on start"),
                (SuggestionsApps.slack, false, choice == .match ? "JIRA-5913"
                    : choice == .title ? "JIRA-5913 Crash on start" : "JIRA-5913 Crash on start \(link)"),
                ("com.apple.Terminal", true, "JIRA-5913"),
            ]
            for (app, terminal, inserted) in expected {
                let field = world.field(app: app, terminal: terminal)
                field.type("JIRA-59")
                #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-5913"] }, "\(app): \(field.rows.map(\.text))")
                #expect(field.press(SuggestionKeys.tab), "\(app)")
                #expect(field.document == inserted, "\(choice) in \(app): \(field.document)")
            }
            for app in [SuggestionsApps.editor, SuggestionsApps.slack] {
                let field = Self.world(command).field(app: app)
                field.type("JIRA-5")
                #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-58", "JIRA-5913"] }, "\(app)")
                #expect(field.press(SuggestionKeys.tab))
                #expect(field.document == "JIRA-58", "\(choice) in \(app), no title, no url: \(field.document)")
            }
        }
    }

    @Test func onlyWhatWasntTypedGoesIn() async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            let world = Self.world(try Self.jira(program))
            let field = world.field()
            field.type("jira-59")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-5913"] }, "\(field.rows.map(\.text))")
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.tab))
            #expect(Self.inserted(field, since: before) == ["13 Crash on start"], "\(Self.inserted(field, since: before))")
            #expect(field.document == "jira-5913 Crash on start", "\(field.document)")
        }
    }

    @Test func rowsPickedOftenAndLateComeFirst() async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            let world = Self.world(try Self.jira(program, without: ["insert"]))
            let order = ["JIRA-4011", "JIRA-4012", "JIRA-433"]

            func pick(_ index: Int?, expecting rows: [String], _ comment: String) {
                let field = world.field()
                field.type("JIRA-4")
                #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == rows }, "\(comment): \(field.rows.map(\.text))")
                guard let index, field.shown(Self.matches) == rows else { return }
                #expect(field.pick(at: index))
                #expect(field.document == rows[index], "\(field.document)")
            }
            pick(2, expecting: order, "nothing picked: the program's order")
            pick(2, expecting: ["JIRA-433", "JIRA-4011", "JIRA-4012"], "JIRA-433 picked")
            pick(1, expecting: ["JIRA-4012", "JIRA-433", "JIRA-4011"], "each picked once: the later first")
            pick(nil, expecting: ["JIRA-433", "JIRA-4012", "JIRA-4011"], "JIRA-433 twice, and last")
            #expect(world.recordedPicks.map(\.match) == ["JIRA-433", "JIRA-4012", "JIRA-433"], "\(world.recordedPicks)")
            #expect(world.recordedPicks.allSatisfy { $0.plugin == Self.key.plugin && $0.source == Self.key.source },
                    "\(world.recordedPicks)")
        }
    }

    enum AppClass: String, CaseIterable, Sendable {
        case ordinary, chat, terminal, noRows
    }

    @Test(arguments: AppClass.allCases)
    func theKeysAreAPluginSourcesInEachClassOfApp(_ kind: AppClass) async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            let command = try Self.jira(program, without: ["insert"])
            let all = ["JIRA-4011", "JIRA-4012", "JIRA-433"]

            func typed(_ text: String = "JIRA-4", rows: [String] = all) -> SuggestionsField {
                let world = Self.world(command)
                let field: SuggestionsField
                switch kind {
                case .ordinary: field = world.field()
                case .chat: field = world.field(app: SuggestionsApps.slack)
                case .terminal: field = world.field(app: "com.apple.Terminal", terminal: true)
                case .noRows: field = world.field(app: SuggestionsApps.remoteDesktop)
                }
                field.type(text)
                if kind != .noRows {
                    #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == rows }, "\(kind): \(field.rows.map(\.text))")
                }
                return field
            }

            switch kind {
            case .ordinary, .chat, .terminal:
                let tab = typed()
                #expect(tab.host.panel?.highlighted == 0, "\(kind): the first row chosen from the start")
                #expect(tab.press(SuggestionKeys.tab))
                #expect(tab.document == "JIRA-4011" && tab.rows.isEmpty, "\(kind): \(tab.document)")
                let enter = typed()
                #expect(enter.press(SuggestionKeys.enter), "\(kind): Return inserts the chosen row at once")
                #expect(enter.document == "JIRA-4011" && enter.rows.isEmpty, "\(kind): \(enter.document)")
                let moved = typed()
                #expect(moved.press(SuggestionKeys.down) && moved.press(SuggestionKeys.down) && moved.press(SuggestionKeys.up))
                #expect(moved.host.panel?.highlighted == 1, "\(kind): \(String(describing: moved.host.panel?.highlighted))")
                #expect(moved.press(SuggestionKeys.enter))
                #expect(moved.document == "JIRA-4012", "\(kind): \(moved.document)")
                for key in [SuggestionKeys.right, SuggestionKeys.escape] {
                    let hidden = typed()
                    #expect(hidden.press(key), "\(kind): \(key.key) hides the rows")
                    #expect(hidden.rows.isEmpty && hidden.document == "JIRA-4", "\(kind): \(hidden.document)")
                    #expect(!hidden.press(SuggestionKeys.enter), "\(kind): hidden, the app's Return")
                    #expect(!hidden.press(SuggestionKeys.tab), "\(kind): hidden, the app's Tab")
                    #expect(hidden.document == "JIRA-4", "\(kind): nothing inserted (\(hidden.document))")
                }
            case .noRows:
                let field = typed()
                field.idle(0.5)
                #expect(field.rows.isEmpty, "\(field.rows.map(\.text))")
                #expect(!field.press(SuggestionKeys.tab) && field.document == "JIRA-4")
            }
        }
    }

    @Test func noApprovalAndOnWhileItExists() async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            let world = Self.world(try Self.jira(program))
            #expect(world.switches.enabled.isEmpty && world.switches.master == nil, "nothing approved, nothing switched on")
            let field = world.field()
            field.type("JIRA-4")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-4011", "JIRA-4012", "JIRA-433"] },
                    "\(field.rows.map(\.text))")
            let calls = program.calls.count
            Self.setCommands([], in: world, field: field)
            field.type(" JIRA-4")
            field.idle(0.5)
            #expect(field.rows.isEmpty, "deleted: \(field.rows.map(\.text))")
            let next = world.field()
            next.type("JIRA-4")
            next.pause(2 * 3600)
            next.type(" JIRA-4")
            next.idle(0.5)
            #expect(next.rows.isEmpty && program.calls.count == calls, "never run again: \(program.calls.count) calls")
        }
    }

    @Test func theMasterSwitchOffMeansItNeverRuns() async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            let world = Self.world(try Self.jira(program, ["query": "true", "queryMinChars": "1"]))
            world.switches.master = false
            for app in [SuggestionsApps.editor, "com.apple.TextEdit", SuggestionsApps.slack] {
                let field = world.field(app: app)
                field.type("JIRA-4")
                field.idle(0.5)
                field.pause(2 * 3600)
                field.type(" JIRA-40")
                field.idle(0.5)
                #expect(field.rows.isEmpty, "\(app): \(field.rows.map(\.text))")
            }
            #expect(program.calls.isEmpty, "never run: \(program.calls)")
        }
    }

    @Test func anAppsSuggestionsOffMeansNoRowsThere() async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            let world = Self.world(try Self.jira(program, ["query": "true", "queryMinChars": "1"]))
            world.switches.apps[SuggestionsApps.editor] = false
            let off = world.field()
            off.type("JIRA-4")
            off.idle(0.8)
            #expect(off.rows.isEmpty, "\(off.rows.map(\.text))")
            #expect(program.calls.allSatisfy { $0.isEmpty }, "nothing typed there went to it: \(program.calls)")
            let on = world.field(app: "com.apple.TextEdit")
            on.type("JIRA-4")
            #expect(on.settle(timeout: Self.wait) { on.shown(Self.matches).starts(with: ["JIRA-4011", "JIRA-4012", "JIRA-433"]) },
                    "another app: \(on.rows.map(\.text))")
        }
    }

    enum MagicKey: String, CaseIterable, Sendable {
        case at = "@", hash = "#"
    }

    @Test(arguments: MagicKey.allCases)
    func aPrefixStartingWithTheMagicKeyIsNeverUsed(_ magic: MagicKey) async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", "\(magic.rawValue)J12\tMagic\n" + Self.listLines)
            let command = try Self.jira(program, ["prefix": Self.quoted(magic.rawValue + "J")])
            let world = SuggestionsWorld()
            world.config.commandTrigger = magic.rawValue
            defer { UIText.commandTrigger = "@" }
            world.config.customCommands = [command]
            world.switches = world.config.suggestionsSettings()
            let state = command.suggestionsState(world.config, status: nil)
            #expect(state?.problem == true && state?.text.isEmpty == false, "Settings says why: \(String(describing: state))")
            let field = world.field()
            field.type("\(magic.rawValue)J1")
            #expect(field.host.composer.draft.hasPrefix(magic.rawValue), "the command list opened: \(field.host.composer.draft)")
            field.idle(0.8)
            #expect(!field.rows.contains { ($0.text + $0.comment).contains("J12") }, "\(field.rows.map(\.text))")
            #expect(program.calls.isEmpty, "never run: \(program.calls)")

            let after = world.field()
            after.type("x \(magic.rawValue)J1")
            #expect(!after.host.composer.draft.hasPrefix(magic.rawValue), "no command list after x: \(after.host.composer.draft)")
            after.idle(0.8)
            #expect(!after.rows.contains { ($0.text + $0.comment).contains("J12") }, "\(after.rows.map(\.text))")
            #expect(program.calls.isEmpty, "never run: \(program.calls)")
        }
    }

    enum Failure: String, CaseIterable, Sendable {
        case missing
        case timeout
        case exitsNonZero
        case garbage
        case tooMuch
    }

    static func breakProgram(_ program: UserProgram, _ failure: Failure) throws {
        switch failure {
        case .missing: try FileManager.default.removeItem(at: program.script)
        case .timeout: try program.setBody("sleep 30")
        case .exitsNonZero:
            try program.setBody(#"printf 'JIRA-4099\tNew one\n'; echo 'jira: not logged in' >&2; exit 3"#)
        case .garbage: try program.setBody(#"printf '{"items": [{"match": "JIRA-4099", "title": "New one"'"#)
        case .tooMuch: try program.setBody(#"yes "$(printf 'JIRA-4099\tNew one')" | head -c 6000000"#)
        }
    }

    static func use(_ field: SuggestionsField) {
        field.fireTimers()
        field.type(" JIRA-4")
    }

    @Test(arguments: Failure.allCases)
    func aFailedRunKeepsTheOldListAndBacksOff(_ failure: Failure) async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            let world = Self.world(try Self.jira(program, ["refresh": #""5m""#, "timeoutSeconds": "4"]))
            let field = world.field()
            field.type("JIRA-40")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-4011", "JIRA-4012"] }, "\(field.rows.map(\.text))")
            #expect(field.settle(timeout: Self.wait) { world.lastStatus?.items == 5 && world.lastStatus?.error == nil },
                    "\(String(describing: world.lastStatus))")

            try Self.breakProgram(program, failure)
            world.clock.advance(6 * 60)
            Self.use(field)
            #expect(field.settle(timeout: Self.wait) { world.lastStatus?.error?.isEmpty == false },
                    "\(failure): the error said (\(String(describing: world.lastStatus)))")
            let status = world.lastStatus
            #expect(status?.items == 5 && status?.paused == false, "\(failure): the old list's items, not paused (\(String(describing: status)))")
            field.type(" JIRA-40")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-4011", "JIRA-4012"] },
                    "\(failure): the old list (\(field.rows.map(\.text)))")
            field.idle(0.3)
            #expect(field.shown(Self.matches) == ["JIRA-4011", "JIRA-4012"], "\(failure): \(field.rows.map(\.text))")

            let failedRun = world.store.lastLoadStarted(Self.key)
            let calls = program.calls.count
            world.clock.advance(40)
            Self.use(field)
            field.idle(0.5)
            #expect(world.store.lastLoadStarted(Self.key) == failedRun && program.calls.count == calls,
                    "\(failure): not run again within a minute")
            world.clock.advance(30)
            Self.use(field)
            #expect(field.settle(timeout: Self.wait) { world.store.lastLoadStarted(Self.key) != failedRun },
                    "\(failure): run again after a minute")
            if failure != .missing {
                #expect(field.settle(timeout: Self.wait) { program.calls.count == calls + 1 }, "\(failure): \(program.calls.count)")
            }
        }
    }

    @Test func theFifthFailureInARowPausesUntilAnEdit() async throws {
        try await inEnglish {
            let program = try UserProgram(#"echo 'jira: not logged in' >&2; exit 3"#)
            try program.write("list.tsv", Self.listLines)
            let command = try Self.jira(program)
            let world = Self.world(command)
            let field = world.field()
            field.type("JIRA-4")
            #expect(field.settle(timeout: Self.wait) { program.calls.count == 1 && world.lastStatus?.error != nil },
                    "\(program.calls.count), \(String(describing: world.lastStatus))")
            for (failure, backOff) in [60.0, 300, 1800, 7200].enumerated() {
                let told = world.statuses.withLock { $0.count }
                world.clock.advance(backOff - 15)
                Self.use(field)
                field.idle(0.3)
                #expect(program.calls.count == failure + 1, "failure \(failure + 1): not run within \(Int(backOff)) s")
                world.clock.advance(30)
                Self.use(field)
                #expect(field.settle(timeout: Self.wait) { program.calls.count == failure + 2 && world.statuses.withLock { $0.count } > told },
                        "after \(Int(backOff)) s: run again (\(program.calls.count))")
            }
            #expect(field.settle(timeout: Self.wait) { world.lastStatus?.paused == true }, "the fifth pauses it: \(String(describing: world.lastStatus))")
            #expect(world.lastStatus?.error?.isEmpty == false)
            #expect(command.suggestionsState(world.config, status: world.lastStatus)?.problem == true, "Settings says so")

            try program.setBody(Self.printsTheList)
            for _ in 1...3 {
                world.clock.advance(3 * 3600)
                Self.use(field)
                field.idle(0.3)
            }
            #expect(program.calls.count == 5 && field.rows.isEmpty, "paused, fixed or not: not run (\(program.calls.count))")

            var edited = command
            let fixed = program.folder.appendingPathComponent("jira-list-fixed")
            try program.writeScript(at: fixed)
            edited.argv = [fixed.path]
            Self.setCommands([edited], in: world, field: field)
            Self.use(field)
            #expect(field.settle(timeout: Self.wait) { program.calls.count == 6 }, "edited: run again (\(program.calls.count))")
            field.type(" JIRA-4")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-4011", "JIRA-4012", "JIRA-433"] },
                    "\(field.rows.map(\.text))")
            #expect(field.settle(timeout: Self.wait) { world.lastStatus?.paused == false && world.lastStatus?.error == nil },
                    "\(String(describing: world.lastStatus))")
        }
    }

    @Test(arguments: ["~", "@"])
    func typingTheCommandIsTypingAName(_ trigger: String) async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            let command = try Self.jira(program)
            defer { UIText.commandTrigger = "@" }
            func typed(_ commands: [CustomCommand]) -> (said: [String], document: String, offered: Bool, ran: Bool, acted: Bool) {
                let world = SuggestionsWorld()
                world.config.commandTrigger = trigger
                world.config.customCommands = commands
                world.switches = world.config.suggestionsSettings()
                let field = world.field()
                field.idle(0.5)
                let calls = program.calls.count
                var said: [String] = []
                var offered = false
                func look() {
                    said += field.rows.map { ProcessWideNames.leftOut(of: $0) }.map { $0.text + " " + $0.comment }
                    said += [field.footer, field.host.noticeAlone ?? ""]
                    offered = offered || field.host.session.composer.paletteMatches.contains { $0.name == "jira" }
                }
                for character in "\(trigger)jira" {
                    field.press(SuggestionKeys.key(character))
                    look()
                }
                field.press(SuggestionKeys.escape)
                field.idle(0.5)
                look()
                let ran = program.calls.count != calls || !program.calls.allSatisfy { $0.isEmpty }
                return (said, field.document, offered, ran, !field.host.opened.isEmpty || !field.host.typedOut.isEmpty)
            }
            let with = typed([command]), without = typed([])
            #expect(!with.offered, "never in the command list")
            #expect(!with.said.contains { $0.contains("Jira issues") }, "its summary isn't said: \(with.said)")
            #expect(with.document == without.document && with.said == without.said,
                    "as with no such command: \(with.document.debugDescription) / \(without.document.debugDescription); said \(with.said.difference(from: without.said))")
            #expect(with.document == "\(trigger)jira", "the name goes in as typed: \(with.document)")
            #expect(!with.acted)
            #expect(!with.ran, "nothing runs: \(program.calls)")
        }
    }

    static func files(in folder: URL) -> [URL] {
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        return all.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
    }

    @Test func itsListIsCachedForTheUserOnlyAndGoesWithTheCommand() async throws {
        try await inEnglish {
            let program = try UserProgram(Self.printsTheList)
            try program.write("list.tsv", Self.listLines)
            let cache = program.folder.appendingPathComponent("cache", isDirectory: true)
            let command = try Self.jira(program)
            let world = Self.world(command)
            world.cacheFolder = cache
            let field = world.field()
            field.type("JIRA-4")
            #expect(field.settle(timeout: Self.wait) { field.shown(Self.matches) == ["JIRA-4011", "JIRA-4012", "JIRA-433"] })
            #expect(field.settle(timeout: Self.wait) { !Self.files(in: cache).isEmpty }, "cached in \(cache.path)")
            for file in Self.files(in: cache) {
                let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
                #expect(permissions == 0o600, "\(file.lastPathComponent): \(String(permissions ?? 0, radix: 8))")
            }

            try program.setBody("exit 1")
            let next = Self.world(command)
            next.cacheFolder = cache
            let launched = next.field()
            launched.type("JIRA-4")
            #expect(launched.settle(timeout: Self.wait) { launched.shown(Self.matches) == ["JIRA-4011", "JIRA-4012", "JIRA-433"] },
                    "the next launch: the cached list (\(launched.rows.map(\.text)))")

            Self.setCommands([], in: next, field: launched)
            launched.type(" JIRA-4")
            #expect(launched.settle(timeout: Self.wait) { Self.files(in: cache).isEmpty },
                    "deleted with the command: \(Self.files(in: cache).map(\.lastPathComponent))")
        }
    }
}
