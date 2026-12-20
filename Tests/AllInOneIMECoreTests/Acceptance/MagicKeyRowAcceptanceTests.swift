import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicKeyRowAcceptanceTests {
    static let choosable = ["~", "!", "@", "#", "$", "%", "^", "&", "*", "+"]
    static let added = ["!", "$", "^"]
    static let older = ["~", "@", "#", "%", "&", "*", "+"]
    static let refused = [
        "(", ")", "_",
        "'", "`", "-", "=", "[", "]", ",", ".", ":", ";", "/", "\\", "?", "\"", "<", ">", "{", "}",
        "a", "Z", "m", "0", "1", "9", " ", "", "~~", "!$", "@a", "＠", "！", "中", "é", "\n", "\t",
    ]

    @Test func theMagicKeyCanBeExactlyTheTenSymbols() {
        #expect(Config.commandTriggers == Self.choosable, "\(Config.commandTriggers)")
        for symbol in Self.choosable {
            #expect(Config.validCommandTrigger(symbol), "\(symbol) isn't a valid magic key")
            #expect(Config.commandTriggerProblem(symbol) == nil, "\(symbol) is refused")
        }
    }

    @Test func atSignIsTheDefault() throws {
        #expect(Config.default.commandTrigger == "@")
        let empty = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        #expect(empty.commandTrigger == "@")
    }

    @Test func anOlderPipeLoadsAndIsWrittenBackAsIs() throws {
        #expect(Config.validCommandTrigger("|"), "| is no longer valid")
        #expect(Config.commandTriggerProblem("|") == nil, "| is refused")
        #expect(!Config.commandTriggers.contains("|"), "| is offered among the symbols")

        let decoded = try JSONDecoder().decode(Config.self, from: Data(#"{"commandTrigger": "|"}"#.utf8))
        #expect(decoded.commandTrigger == "|", "a file's | is read as \(decoded.commandTrigger)")
        let encoded = try JSONEncoder().encode(decoded)
        let object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["commandTrigger"] as? String == "|", "| isn't written back: \(object["commandTrigger"] ?? "nothing")")
        #expect(try JSONDecoder().decode(Config.self, from: encoded).commandTrigger == "|")

        var set = Config.default
        set.commandTrigger = "|"
        #expect(set.commandTrigger == "|", "| set is \(set.commandTrigger)")

        let folder = try Self.folder("pipe-file")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("config.json")
        try Data(#"{"inputLanguages":["zh","en"],"commandTrigger":"|"}"#.utf8).write(to: file)
        let loaded = try Config.load(from: file)
        #expect(loaded.commandTrigger == "|", "the file's | is loaded as \(loaded.commandTrigger)")
        let again = folder.appendingPathComponent("again.json")
        try loaded.write(to: again)
        #expect(try Config.load(from: again).commandTrigger == "|", "| isn't kept through a save")
        #expect(Self.fileTrigger(again) == "|", "the saved file says \(Self.fileTrigger(again) ?? "nothing")")
    }

    @Test func settingsShowsAnOlderPipeAndNeverRewritesIt() throws {
        let (service, store, file) = try Self.settings(language: "en", trigger: "|")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        #expect(store.config.commandTrigger == "|", "Settings reads | as \(store.config.commandTrigger)")
        let field = try #require(service.document().field("commandTrigger"), "no commandTrigger field")
        #expect(field.value == .string("|"), "the magic key is shown as \(String(describing: field.value))")

        store.save()
        #expect(Self.fileTrigger(file) == "|", "a save with nothing changed rewrote it: \(Self.fileTrigger(file) ?? "nothing")")
        let other = service.set("typeOut", to: .bool(!store.config.typeOut))
        #expect((try? other.get()) != nil, "another setting couldn't be changed: \(other)")
        #expect(Self.fileTrigger(file) == "|", "saving another setting rewrote it: \(Self.fileTrigger(file) ?? "nothing")")
        #expect(try Config.load(from: file).commandTrigger == "|")
        #expect(SettingsStore(configURL: file).config.commandTrigger == "|", "Settings opened again reads it otherwise")
        #expect(service.document().field("commandTrigger")?.value == .string("|"))
    }

    @Test func syncSendsAnOlderPipeAsItIs() {
        var config = Config.default
        config.commandTrigger = "|"
        let values = ICloudSync.values(of: config, in: Set(ICloudSync.Category.allCases))
        #expect(values["commandTrigger"] == .string("|"), "sent as \(String(describing: values["commandTrigger"]))")
    }

    @Test func theNewSymbolsLoadAndSaveLikeTheOlderOnes() throws {
        let folder = try Self.folder("new-symbols-file")
        defer { try? FileManager.default.removeItem(at: folder) }
        for symbol in Self.added + Self.older {
            #expect(Config.validCommandTrigger(symbol), "\(symbol) isn't valid")
            #expect(Config.commandTriggerProblem(symbol) == nil, "\(symbol) is refused")
            let json = try JSONSerialization.data(withJSONObject: ["commandTrigger": symbol])
            #expect(try JSONDecoder().decode(Config.self, from: json).commandTrigger == symbol, "\(symbol) isn't read")
            var config = Config.default
            config.commandTrigger = symbol
            #expect(config.commandTrigger == symbol, "\(symbol) isn't kept when set")
            let file = folder.appendingPathComponent("config-\(symbol.unicodeScalars.first?.value ?? 0).json")
            try config.write(to: file)
            #expect(try Config.load(from: file).commandTrigger == symbol, "\(symbol) isn't read back from the file")
        }
    }

    @Test func settingsTakesTheNewSymbolsLikeTheOlderOnes() throws {
        for language in ["en", "zh"] {
            let (service, store, file) = try Self.settings(language: language, trigger: nil)
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            for symbol in Self.added + Self.older + ["!"] {
                let result = service.set("commandTrigger", to: .string(symbol))
                #expect((try? result.get()) != nil, "\(language): \(symbol) refused: \(result)")
                #expect(store.config.commandTrigger == symbol, "\(language): \(symbol) set is \(store.config.commandTrigger)")
                #expect(service.document().field("commandTrigger")?.value == .string(symbol), "\(language): \(symbol) not shown")
                #expect(try Config.load(from: file).commandTrigger == symbol, "\(language): \(symbol) not saved")
            }
        }
    }

    @Test func syncTakesTheNewSymbolsLikeTheOlderOnes() {
        #expect(ICloudSync.category(of: "commandTrigger") == .settings, "the magic key doesn't sync with the settings")
        let env = ICloudSync.Environment()
        for symbol in Self.added + Self.older {
            #expect(ICloudSync.problem("commandTrigger", .string(symbol), environment: env) == nil, "\(symbol) refused from iCloud")
            var base = Config.default
            base.commandTrigger = symbol == "~" ? "#" : "~"
            let result = ICloudSync.applying(["commandTrigger": .string(symbol)], to: base, environment: env)
            #expect(result.config.commandTrigger == symbol, "\(symbol) from iCloud is \(result.config.commandTrigger)")
            #expect(result.applied.contains("commandTrigger") && result.rejected.isEmpty, "\(symbol): \(result.rejected)")
            var mine = Config.default
            mine.commandTrigger = symbol
            #expect(ICloudSync.values(of: mine, in: [.settings])["commandTrigger"] == .string(symbol), "\(symbol) isn't sent")
        }
    }

    @Test func theRequestFieldTreatsTheNewSymbolsLikeTheOlderOnes() async throws {
        var outcomes: [String: String] = [:]
        for symbol in Self.added + Self.older {
            var config = AIC.base
            config.commandTrigger = symbol == "~" ? "#" : "~"
            let apple = AICAppleStub([AIC.answer([("commandTrigger", symbol)])])
            let answer = try await AIC.service(apple).ask("use \(symbol) as the magic key", context: AIC.context(config))
            outcomes[symbol] = Self.requestOutcome(answer.text, symbol: symbol, config: config)
        }
        #expect(Set(outcomes.keys) == Set(Self.choosable), "asked for \(outcomes.keys.sorted())")
        let reference = try #require(outcomes["%"])
        #expect(reference == "applied", "the request field answers \(reference) for %")
        for symbol in Self.added {
            #expect(outcomes[symbol] == "applied", "\(symbol): \(outcomes[symbol] ?? "-"); % (older): \(reference)")
        }
        for symbol in Self.older {
            #expect(outcomes[symbol] == "applied", "older \(symbol): \(outcomes[symbol] ?? "-"); %: \(reference)")
        }
    }

    @Test func theRequestFieldRefusesEverythingElseWithTheSymbolsThatWork() async throws {
        var config = AIC.base
        config.commandTrigger = "^"
        for value in Self.refused + ["|"] {
            let shown = String(reflecting: value)
            let apple = AICAppleStub([AIC.answer([("commandTrigger", value)])])
            let answer = try await AIC.service(apple).ask("use \(value) as the magic key", context: AIC.context(config))
            for chinese in [false, true] {
                let language = chinese ? "zh" : "en"
                guard let line = Self.requestRefusal(answer.text, config: config, env: AIC.env(chinese: chinese)) else {
                    Issue.record("\(language): \(shown) was previewed")
                    continue
                }
                let listed = Self.listedSymbols(line)
                #expect(listed.count == 10 && Set(listed) == Set(Self.choosable), "\(language): \(shown): lists \(listed) in \(line)")
            }
        }
    }

    @Test func typingANewMagicKeyOpensTheCommandList() {
        for symbol in Self.added {
            for input in [Language.english, .chinese] {
                let composer = Self.composer(trigger: symbol, input: input)
                let response = composer.handleKeyDown(k(symbol))
                #expect(response.handled, "\(symbol) (\(input)) not taken")
                #expect(composer.draft == symbol, "\(symbol) (\(input)): draft \(composer.draft)")
                #expect(!composer.paletteMatches.isEmpty, "\(symbol) (\(input)) opened no command list")
            }
            let composer = Self.composer(trigger: symbol, input: .english)
            for key in [symbol, "i", "m"] { _ = composer.handleKeyDown(k(key)) }
            #expect(composer.paletteQuery == "im", "\(symbol): query \(composer.paletteQuery)")
            _ = composer.handleKeyDown(KeyEvent(keyCode: VirtualKey.tab, characters: "\t"))
            #expect(composer.draft == "\(symbol)improve ", "\(symbol): draft \(composer.draft)")
            #expect(composer.draftCommand == .improve, "\(symbol): \(String(describing: composer.draftCommand))")
        }
    }

    @Test func theNewSymbolsAreOrdinaryTextWhenNotTheMagicKey() {
        for symbol in Self.added {
            let composer = Self.composer(trigger: "@", input: .english)
            let response = composer.handleKeyDown(k(symbol))
            #expect(!response.handled && composer.draft.isEmpty && composer.paletteMatches.isEmpty, "\(symbol) with @")
        }
    }

    @Test func everythingElseIsRefusedWithTheSymbolsThatWork() throws {
        for value in Self.refused {
            let shown = String(reflecting: value)
            #expect(!Config.validCommandTrigger(value), "\(shown) is valid")
            let problem = try #require(Config.commandTriggerProblem(value), "\(shown) isn't refused")
            for language in ["en", "zh"] {
                let listed = Self.listedSymbols(problem.message(language: language))
                #expect(listed.count == 10 && Set(listed) == Set(Self.choosable),
                        "\(shown) (\(language)): lists \(listed) in \(problem.message(language: language))")
            }
            let json = try JSONSerialization.data(withJSONObject: ["commandTrigger": value])
            #expect(try JSONDecoder().decode(Config.self, from: json).commandTrigger == "@", "\(shown) in a file isn't @")
        }
    }

    @Test func settingsRefusesEverythingElseWithTheSymbolsThatWork() throws {
        for language in ["en", "zh"] {
            let (service, store, file) = try Self.settings(language: language, trigger: "^")
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            for value in Self.refused {
                let shown = String(reflecting: value)
                guard case let .failure(problem) = service.set("commandTrigger", to: .string(value)) else {
                    Issue.record("\(language): \(shown) was taken")
                    continue
                }
                #expect(problem.code == .badValue && problem.field == "commandTrigger", "\(language): \(shown): \(problem)")
                let listed = Self.listedSymbols(problem.message)
                #expect(listed.count == 10 && Set(listed) == Set(Self.choosable),
                        "\(language): \(shown): lists \(listed) in \(problem.message)")
                #expect(store.config.commandTrigger == "^", "\(language): \(shown) changed it to \(store.config.commandTrigger)")
            }
            #expect(try Config.load(from: file).commandTrigger == "^", "\(language): the file's magic key changed")
        }
    }

    @Test func syncRefusesEverythingElse() {
        let env = ICloudSync.Environment()
        var base = Config.default
        base.commandTrigger = "$"
        for value in Self.refused {
            let shown = String(reflecting: value)
            #expect(ICloudSync.problem("commandTrigger", .string(value), environment: env) != nil, "\(shown) taken from iCloud")
            let result = ICloudSync.applying(["commandTrigger": .string(value)], to: base, environment: env)
            #expect(result.config.commandTrigger == "$", "\(shown) from iCloud changed it to \(result.config.commandTrigger)")
        }
    }

    static func composer(trigger: String, input: Language) -> Composer {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.inputLanguages = [.chinese, .english]
        composer.setInputMode(input)
        composer.commands = Command.builtins
        composer.commandTrigger = trigger
        composer.characterBeforeCaret = { nil }
        return composer
    }

    static func listedSymbols(_ message: String) -> [String] {
        let colon = [message.range(of: ": ", options: .backwards), message.range(of: "：", options: .backwards)]
            .compactMap { $0 }.max { $0.upperBound < $1.upperBound }
        guard let colon else { return [] }
        return message[colon.upperBound...].split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func requestOutcome(_ answer: String, symbol: String, config: Config) -> String {
        let proposal: AIConfig.Proposal
        do {
            proposal = try AIConfig.parse(answer)
        } catch {
            return "unreadable: \(error)"
        }
        switch AIConfig.preview(proposal, config: config, environment: AIC.env()) {
        case let .success(preview):
            var applied = config
            _ = AIConfig.apply(preview.edits, to: &applied)
            return applied.commandTrigger == symbol ? "applied" : "previewed, applied as \(applied.commandTrigger)"
        case let .failure(failure):
            return "no preview: \(failure)"
        }
    }

    static func requestRefusal(_ answer: String, config: Config, env: AIConfig.Environment) -> String? {
        let proposal = try? AIConfig.parse(answer)
        let outcome = proposal.map { AIConfig.preview($0, config: config, environment: env) } ?? .failure(.notUnderstood)
        guard case let .failure(failure) = outcome else { return nil }
        return AIConfig.failureLine(failure, proposal: proposal, config: config, environment: env)
    }

    static func settings(language: String, trigger: String?) throws -> (SettingsService, SettingsStore, URL) {
        let folder = try folder("settings-\(language)")
        let file = folder.appendingPathComponent("config.json")
        var object: [String: Any] = ["inputLanguages": ["zh", "en"], "uiLanguage": language]
        if let trigger { object["commandTrigger"] = trigger }
        try JSONSerialization.data(withJSONObject: object).write(to: file)
        let store = SettingsStore(configURL: file)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins"))
        return (SettingsService(store: store, platform: .mac, library: library, secrets: .inMemory()), store, file)
    }

    static func folder(_ name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("magic-key-row-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func fileTrigger(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return object["commandTrigger"] as? String
    }
}
