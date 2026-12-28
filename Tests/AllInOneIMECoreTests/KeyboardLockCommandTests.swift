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
                     language: String = "en") -> [OneAt.Action] {
        let named = letters.map { Command.palette($0, in: commands, usage: CommandUsage(), limit: .max) } ?? []
        var input = OneAt.Input(text: text, letters: letters, commands: commands, named: named, instant: { _ in apps })
        input.language = language
        return OneAt.actions(input)
    }

    @Test(arguments: ["lock", "Lock", "lock keyboard", "lock key", "lock the keyboard", "keyboard lock", "clean keyboard",
                      "clean the keyboard", "锁键盘", "锁住键盘", "擦键盘", "鎖鍵盤"])
    func itsNameIsTheFirstRow(typed: String) {
        let letters = typed.allSatisfy { $0.isASCII && $0.isLetter } ? typed : nil
        #expect(Self.rows(typed, letters: letters).first == Self.lock)
    }

    @Test func itsNameInTheInterfaceLanguage() {
        #expect(Self.rows("Tastatur sperren", language: "de").first == Self.lock)
        #expect(Self.rows("Tastatur sperren", language: "en").first != Self.lock)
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

    @Test func aCommandOfTheUsersNamedLockStaysFirst() throws {
        let commands = Command.catalog([CustomCommand(name: "lock", type: .prompt, prompt: "x")])
        let own = try #require(commands.first { $0.name == "lock" })
        #expect(Array(Self.rows("lock", letters: "lock", commands: commands).prefix(2)) == [.command(own), Self.lock])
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

    @Test func onlyAMacOffersIt() {
        let windows = Platform.$override.withValue(Platform(terms: .windows)) { Command.catalog([]) }
        #expect(!windows.contains(.lockKeyboard) && windows.contains(.stats))
        #expect(Command.catalog([]).contains(.lockKeyboard))
        #expect(!Self.rows("lock keyboard", commands: windows).contains(Self.lock))
    }
}
