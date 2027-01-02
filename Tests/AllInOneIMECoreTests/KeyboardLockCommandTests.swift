import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct KeyboardLockCommandTests {
    static let typing = OneAtTypingTests()
    static let lock = OneAt.Action.command(.lockKeyboard)

    static func locks(_ host: FakeHost) -> Int { host.platformActions.filter { $0 == .lockKeyboard }.count }

    static func rows(_ text: String, letters: String? = nil, apps: [SearchResult] = [], commands: [Command] = Command.builtins,
                     language: String = "en", noAI: Bool = false) -> [OneAt.Action] {
        let named = letters.map { Command.palette($0, in: commands, usage: CommandUsage(), limit: .max) } ?? []
        var input = OneAt.Input(text: text, letters: letters, commands: commands, named: named, noAI: noAI, instant: { _ in apps })
        input.language = language
        return OneAt.actions(input)
    }

    @Test(arguments: ["lock", "Lock", "lock keyboard", "lock key", "lock the keyboard", "keyboard lock", "clean keyboard",
                      "clean the keyboard", "锁键盘", "锁住键盘", "擦键盘", "鎖鍵盤"])
    func itsNameIsTheFirstRow(typed: String) {
        let letters = typed.allSatisfy { $0.isASCII && $0.isLetter } ? typed : nil
        #expect(Self.rows(typed, letters: letters).first == Self.lock)
    }

    @Test func itsNameInTheInterfaceLanguage() throws {
        let data = try Data(contentsOf: PinyinSchemeTests.package.appendingPathComponent("Resources/Localizable.xcstrings"))
        let lookup = InterfaceText.tableLookup(try StringCatalog.tables(from: data))
        for language in StringCatalogCheck.languages {
            #expect(lookup("Lock Keyboard", language)?.isEmpty == false, "\(language)")
        }
        #expect(Self.rows("锁住键盘", language: "zh-Hans").first == Self.lock)
    }

    @Test(arguments: ["clean", "keyboard", "键盘", "锁", "lo", "lock", "锁键盘"])
    func withoutAIReturnLocksOnTheSameNames(typed: String) {
        let letters = typed.allSatisfy { $0.isASCII && $0.isLetter } ? typed : nil
        let rows = Self.rows(typed, letters: letters, noAI: true)
        #expect((rows.first == Self.lock) == ["lock", "锁键盘"].contains(typed), "\(rows.map(\.id))")
        let app = SearchResult(name: "Clean", path: "/Applications/Clean.app")
        let beside = Self.rows("clean", letters: "clean", apps: [app], noAI: true)
        #expect(Array(beside.prefix(2)) == [.open(app), Self.lock], "\(beside.map(\.id))")
    }

    @Test(arguments: ["lo", "keyboard", "lock", "lockkeyboard"], [false, true])
    func theVoiceKeyNeverLocks(typed: String, english: Bool) {
        let composer = Composer(engine: FakeEngine(), voiceEnabled: true, actionKey: .enter)
        composer.commands = Command.builtins
        composer.setInputMode(english ? .english : .chinese)
        for character in "@" + typed { _ = composer.handleKeyDown(KeyEvent(keyCode: 0, characters: String(character))) }
        let effects = composer.startVoice()
        #expect(!effects.contains(.lockKeyboard), "\(effects)")
        #expect(effects.contains { if case .startVoice = $0 { true } else { false } }, "\(effects)")
    }

    @Test func beingUsedNeverMakesItTheFirstOfAllCommands() async {
        await withInterfaceLanguage("en") {
            let (host, _) = Self.typing.field(english: true)
            for _ in 0..<5 {
                host.type("@lock")
                host.press(FakeHost.enter)
            }
            #expect(Self.locks(host) == 5)
            host.type("@")
            #expect(host.composer.oneAtRows.last == Self.lock, "\(host.composer.oneAtRows.map(\.id))")
        }
    }

    @Test(arguments: ["clean", "keyboard", "clean the", "键盘", "锁", "擦"])
    func aStartOfItsNameListsItWithoutBeingTheDefault(typed: String) {
        let letters = typed.allSatisfy { $0.isASCII && $0.isLetter } ? typed : nil
        let rows = Self.rows(typed, letters: letters)
        #expect(rows.first == .write(.question) && rows.contains(Self.lock), "\(rows.map(\.id))")
        let app = SearchResult(name: "Keyboard Maestro", path: "/Applications/Keyboard Maestro.app")
        #expect(Self.rows(typed, letters: letters, apps: [app]).first == .open(app))
    }

    @Test(arguments: ["l", "lo", "loc", "k", "key", "board", "c", "cl", "lock the door", "clean the kitchen", "keyboard shortcuts", "锁门"])
    func otherWordsDoNotListIt(typed: String) {
        let letters = typed.allSatisfy { $0.isASCII && $0.isLetter } ? typed : nil
        #expect(!Self.rows(typed, letters: letters).contains(Self.lock))
    }

    @Test(arguments: ["lock", "Lock", "LOCK"]) func aCommandOfTheUsersNamedLockStaysFirst(typed: String) throws {
        let commands = Command.catalog([CustomCommand(name: "lock", type: .prompt, prompt: "x")])
        let own = try #require(commands.first { $0.name == "lock" })
        #expect(Array(Self.rows(typed, letters: typed, commands: commands).prefix(2)) == [.command(own), Self.lock])
    }

    @Test func returnLocksWithTheWholeNameShown() async throws {
        for (language, name, about) in [("en", "Lock Keyboard", "3 seconds"), ("zh-Hans", "锁住键盘", "3 秒")] {
            try await withInterfaceLanguage(language) {
                let (host, _) = Self.typing.field(english: true, language: language)
                host.type("@lock keyboard")
                let row = try #require(host.panel?.shown.rows.first)
                #expect(host.panel?.shown.rows.count == 1)
                #expect(row.text == name, "\(row.text)")
                #expect(row.comment.contains(about), "\(row.comment)")
                #expect(Self.locks(host) == 0)
                #expect(host.press(FakeHost.enter))
                #expect(Self.locks(host) == 1 && host.document.isEmpty && host.panel == nil)
            }
        }
    }

    @Test func pinyinIsPickedFirstAndTheNextReturnLocks() async {
        await withInterfaceLanguage("en") {
            let (host, _) = Self.typing.field(words: ["suojianpan": ["锁键盘"]])
            host.type("@suojianpan")
            #expect(host.press(FakeHost.enter))
            #expect(Self.locks(host) == 0, "the letters go in")
            let (picked, _) = Self.typing.field(words: ["suojianpan": ["锁键盘"]])
            picked.type("@suojianpan ")
            #expect(picked.panel?.shown.rows.first?.text == "Lock Keyboard" && Self.locks(picked) == 0)
            #expect(picked.press(FakeHost.enter))
            #expect(Self.locks(picked) == 1 && picked.document.isEmpty)
        }
    }

    @Test func itsPinyinPickedAsOtherCharactersStillLocks() async {
        await withInterfaceLanguage("en") {
            let words = ["suojianpan": ["所见盘", "锁键盘"], "suojian": ["所见"]]
            let (host, _) = Self.typing.field(words: words)
            host.type("@suojianpan ")
            #expect(host.composer.draft == "@所见盘" && Self.locks(host) == 0)
            #expect(host.composer.oneAtRows.first == Self.lock, "\(host.composer.oneAtRows.map(\.id))")
            #expect(host.press(FakeHost.enter))
            #expect(Self.locks(host) == 1 && host.document.isEmpty)
            let (letters, _) = Self.typing.field(words: words)
            letters.type("@suojianpan")
            #expect(letters.press(FakeHost.enter))
            #expect(Self.locks(letters) == 0 && letters.composer.draft == "@suojianpan")
            #expect(letters.press(FakeHost.enter))
            #expect(Self.locks(letters) == 1)
            let (other, _) = Self.typing.field(words: words)
            other.type("@suojian ")
            #expect(other.composer.draft == "@所见" && !other.composer.oneAtRows.contains(Self.lock))
            other.type("pan")
            #expect(other.composer.oneAtRows.first != Self.lock, "\(other.composer.oneAtRows.map(\.id))")
        }
    }

    @Test func inChineseTheNameInLettersLocksAndOtherLettersGoIn() async {
        await withInterfaceLanguage("en") {
            let (host, _) = Self.typing.field()
            host.type("@lock")
            #expect(host.panel?.shown.footer.contains("Lock Keyboard") == true, "\(host.panel?.shown.footer ?? "")")
            #expect(host.press(FakeHost.enter))
            #expect(Self.locks(host) == 1)
            let (other, _) = Self.typing.field()
            other.type("@clean")
            #expect(other.press(FakeHost.enter))
            #expect(Self.locks(other) == 0)
        }
    }

    @Test func onlyAMacOffersItAndTakesItsName() {
        let own = CustomCommand(name: "lockkeyboard", type: .prompt, prompt: "x")
        Platform.$override.withValue(Platform(terms: .windows)) {
            let commands = Command.catalog([own])
            #expect(!commands.contains(.lockKeyboard) && commands.contains(.stats))
            #expect(commands.last?.custom == own && own.problem(among: []) == nil)
            #expect(!Self.rows("lock keyboard", commands: commands).contains(Self.lock))
            var config = Config.default
            config.customCommands = [own]
            #expect(config.freeBuiltinNames(taken: []).isEmpty && !config.isBuiltinName("lockkeyboard"))
            #expect(!Command.included.contains(.lockKeyboard) && !Composer(engine: FakeEngine()).commands.contains(.lockKeyboard))
            #expect(["keyboard", "lock keyboard", "擦键盘"].allSatisfy { !BuiltinSearchWords.matching($0).contains("lockkeyboard") })
        }
        #expect(BuiltinSearchWords.matching("lock keyboard") == ["lockkeyboard"])
        #expect(Composer(engine: FakeEngine()).commands.contains(.lockKeyboard))
        #expect(Command.catalog([own]).contains(.lockKeyboard) && own.problem(among: []) == .nameTaken)
    }
}
