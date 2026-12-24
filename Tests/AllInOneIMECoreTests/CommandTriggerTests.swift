import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, MemorySecrets())
struct CommandTriggerTests {
    static let notSymbols = ["a", "Z", "q", "0", "7", " ", "\t", "\n", "\u{3000}", "", "~~", "@@", "＠", "～", "é", "中", "~\u{301}"]
    static let typing = ["'", ";", "=", "-", ",", ".", "/", "[", "]", "\\", "`", ":", "?", "\"", "(", ")", "<", ">",
                         "{", "}", "_"]

    @Test(arguments: notSymbols)
    func whatIsNotOneSymbolIsRefused(_ value: String) throws {
        #expect(Config.commandTriggerProblem(value) == .notASymbol)
        #expect(!Config.validCommandTrigger(value))
        try expectFallsBackToAtSign(value)
    }

    @Test(arguments: typing)
    func aSymbolTypingNeedsIsRefused(_ symbol: String) throws {
        #expect(Config.commandTriggerProblem(symbol) == .typingSymbol(symbol))
        #expect(!Config.validCommandTrigger(symbol))
        try expectFallsBackToAtSign(symbol)
    }

    @Test func whatIsLeftIsTheNumberRowsSymbolsAndTheBar() {
        #expect(Config.commandTriggers == ["~", "!", "@", "#", "$", "%", "^", "&", "*", "+"])
        let symbols = (33...126).compactMap(UnicodeScalar.init).map(String.init).filter { !$0.first!.isLetter && !$0.first!.isNumber }
        #expect(Set(symbols) == Set(Config.commandTriggers + ["|"] + Self.typing))
        for trigger in Config.commandTriggers + ["|"] { #expect(Config.commandTriggerProblem(trigger) == nil, "\(trigger)") }
        #expect(Config.punctuationTriggers.allSatisfy { Config.commandTriggers.contains(String($0)) })
    }

    @Test(arguments: ["!", "$", "^", "|"])
    func theNewSymbolsAndTheBarAreKept(_ symbol: String) throws {
        let data = try JSONEncoder().encode(["commandTrigger": symbol])
        let read = try JSONDecoder().decode(Config.self, from: data)
        #expect(read.commandTrigger == symbol)
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(read)) as? [String: Any]
        #expect(written?["commandTrigger"] as? String == symbol)
        var config = Config.default
        config.commandTrigger = symbol
        #expect(config.commandTrigger == symbol)
    }

    func expectFallsBackToAtSign(_ value: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let data = try JSONEncoder().encode(["commandTrigger": value])
        #expect(try JSONDecoder().decode(Config.self, from: data).commandTrigger == "@", sourceLocation: sourceLocation)
        var config = Config.default
        config.commandTrigger = "~"
        config.commandTrigger = value
        #expect(config.commandTrigger == "@", sourceLocation: sourceLocation)
    }

    func service(_ text: String = "{}") throws -> (SettingsService, URL) {
        let folder = TestScratch.temporary("command-trigger-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        return (SettingsService(store: SettingsStore(configURL: url), platform: .windows, library: library), url)
    }

    @Test func settingsRefusesWithWhatWorksInstead() throws {
        let (service, url) = try service(#"{"commandTrigger": "~"}"#)
        for value in ["-", ",", "a", " "] {
            guard case let .failure(problem) = service.set("commandTrigger", to: .string(value)) else {
                Issue.record("\(value) taken")
                continue
            }
            #expect(problem.code == .badValue && problem.field == "commandTrigger")
            #expect(problem.message == Config.commandTriggerProblem(value)?.errorDescription)
            #expect(problem.message.contains("~ ! @ # $ % ^ & * +"), "\(problem.message)")
            if value == "-" || value == "," { #expect(problem.message.hasPrefix(value), "\(problem.message)") }
            #expect(try Config.load(from: url).commandTrigger == "~")
        }
        #expect((try? service.set("commandTrigger", to: .string("#")).get()) != nil)
        #expect(try Config.load(from: url).commandTrigger == "#")
        #expect((try? service.set("commandTrigger", to: .string("!")).get()) != nil)
        #expect(try Config.load(from: url).commandTrigger == "!")
    }

    @Test func theMessagesAreInEveryLanguage() throws {
        #expect(Config.CommandTriggerProblem.typingSymbol(",").message(language: "zh-Hans")
            == ", 打字时要用（拼音或中文标点），不能用来打开命令。可以用：~ ! @ # $ % ^ & * +")
        #expect(Config.CommandTriggerProblem.notASymbol.message(language: "en")
            == "The magic key's character must be one symbol, not a letter, digit or space. These work: ~ ! @ # $ % ^ & * +")
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Localizable.xcstrings"))
        let tables = try StringCatalog.tables(from: data)
        let keys = ["The magic key's character must be one symbol, not a letter, digit or space. These work: %@",
                    "%@ is needed for typing (pinyin or Chinese punctuation), so it can't open commands. These work: %@"]
        for language in StringCatalogCheck.languages {
            for key in keys {
                let translated = try #require(tables[language]?[key], "\(language): \(key)")
                #expect(translated != key && StringCatalogCheck.arguments(translated) == StringCatalogCheck.arguments(key),
                        "\(language): \(translated)")
            }
        }
    }

    @Test func otherSymbolsStillTypeWithAnAllowedTrigger() {
        for trigger in Config.commandTriggers + ["|"] {
            let composer = Composer(engine: FakeEngine(), actionKey: .enter)
            composer.commands = Command.builtins
            composer.commandTrigger = trigger
            composer.characterBeforeCaret = { "好" }
            for symbol in Self.typing {
                _ = composer.handleKeyDown(k(symbol))
                #expect(composer.draft.isEmpty && composer.paletteMatches.isEmpty, "\(trigger): \(symbol) opened the list")
            }
            composer.characterBeforeCaret = { "\n" }
            #expect(composer.handleKeyDown(k(trigger)).handled && composer.draft == trigger && !composer.paletteMatches.isEmpty,
                    "\(trigger) didn't open the list")
        }
    }

    @Test(arguments: Config.commandTriggers + ["|"])
    func punctuationThatIsNotTheMagicKeyIsTheEngines(_ trigger: String) throws {
        for symbol in Config.punctuationTriggers.map(String.init).sorted() where symbol != trigger {
            for before: Character? in [nil, " ", "好"] {
                let engine = FakeEngine()
                let composer = Composer(engine: engine, actionKey: .enter)
                composer.commands = Command.builtins
                composer.commandTrigger = trigger
                composer.characterBeforeCaret = { before }
                _ = composer.handleKeyDown(k(symbol))
                let after = before.map { "after \"\($0)\"" } ?? "at the start"
                #expect(composer.draft.isEmpty && composer.paletteMatches.isEmpty, "\(trigger): \(symbol) \(after) opened the list")
                let scalar = try #require(symbol.unicodeScalars.first)
                #expect(engine.keys.last?.keycode == Int32(scalar.value), "\(trigger): \(symbol) \(after) didn't reach the engine")
            }
        }
    }

    @Test(arguments: ["!", "$", "^"])
    func aPunctuationTriggerWhilePinyinIsComposedIsTheEngines(_ trigger: String) throws {
        let engine = FakeEngine()
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.commands = Command.builtins
        composer.commandTrigger = trigger
        composer.characterBeforeCaret = { "好" }
        for letter in "nihao" { _ = composer.handleKeyDown(k(String(letter))) }
        _ = composer.handleKeyDown(k(trigger))
        #expect(composer.draft.isEmpty && composer.paletteMatches.isEmpty, "\(trigger) opened the list while composing")
        let scalar = try #require(trigger.unicodeScalars.first)
        #expect(engine.keys.last?.keycode == Int32(scalar.value), "\(trigger) didn't reach the engine")
    }
}
