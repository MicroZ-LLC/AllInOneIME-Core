import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, MacTerms())
struct KeyboardLockCommandAcceptanceTests {
    typealias Rows = SystemSettingsRowAcceptanceTests
    typealias Voice = SystemSettingsRowVoiceAcceptanceTests

    static let lock = OneAt.Action.command(.lockKeyboard)
    static let document = "hello\n"
    static let names = [
        "lock", "Lock", "LOCK", "lock keyboard", "Lock Keyboard", "LOCK KEYBOARD", "clean keyboard", "Clean Keyboard",
        "CLEAN KEYBOARD", "锁键盘", "锁住键盘", "擦键盘", "鎖鍵盤", "擦鍵盤",
    ]
    static let pinyin = [("suojianpan", "锁键盘"), ("suozhujianpan", "锁住键盘"), ("cajianpan", "擦键盘"), ("jianpan", "键盘")]

    func host(chinese: Bool = false, language: String = "en", selected: String? = nil, apps: [SearchResult] = [],
              noAI: Bool = false, used: Locked<CommandUsage> = Locked(initialState: CommandUsage())) -> FakeHost {
        NamedGlyphs.load()
        var config = Config.default
        config.uiLanguage = language
        config.commandTrigger = "@"
        config.provider = .apple
        config.claudeInBackground = false
        if noAI { config.appProfiles[Rows.editor] = AppProfile(noAI: true) }
        let settings = config, engine = FakeEngine()
        for (letters, word) in Self.pinyin { engine.dictionary[letters] = [word] }
        var services = SessionServices(
            converter: Converter(loadConfig: { settings }, loadJargon: { _ in [] }, appleModel: OneAtAcceptanceTests.Model()),
            loadSettings: { settings })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.instantResults = { _, _ in apps }
        services.loadCommandUsage = { used.withLock { $0 } }
        services.saveCommandUsage = { saved in used.withLock { $0 = saved } }
        let host = FakeHost(services: services)
        host.app = Rows.editor
        host.document = selected ?? Self.document
        if let selected { host.selection = 0..<(selected as NSString).length }
        host.focus()
        host.composer.setInputMode(chinese ? .chinese : .english)
        return host
    }

    func locks(_ host: FakeHost) -> Int { host.platformActions.filter { $0 == .lockKeyboard }.count }

    func highlighted(_ host: FakeHost) -> OneAt.Action? {
        let rows = host.composer.oneAtRows, place = host.composer.oneAtHighlighted
        return rows.indices.contains(place) ? rows[place] : nil
    }

    func expectLocked(_ host: FakeHost, document: String = Self.document, _ note: String,
                      sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(locks(host) == 1, "\(note): \(host.platformActions)", sourceLocation: sourceLocation)
        #expect(host.document == document, "\(note): \(host.document)", sourceLocation: sourceLocation)
        #expect(host.panel == nil, "\(note): \(host.panel?.rows.map(\.text) ?? [])", sourceLocation: sourceLocation)
        #expect(!host.composer.isComposing && host.composer.draft.isEmpty, "\(note): \(host.composer.draft)",
                sourceLocation: sourceLocation)
        #expect(host.settingsOpened.isEmpty && host.opened.isEmpty && host.copied.isEmpty, "\(note)", sourceLocation: sourceLocation)
    }

    func expectNotTheDefault(_ typed: String, in host: FakeHost, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(highlighted(host) != Self.lock && host.composer.oneAtRows.first != Self.lock,
                "\(typed): \(host.composer.oneAtRows.map(\.id))", sourceLocation: sourceLocation)
        host.press(FakeHost.enter)
        #expect(locks(host) == 0, "\(typed): Return locked", sourceLocation: sourceLocation)
    }

    @Test func itIsABuiltInOnAMacOnly() {
        #expect(Command.lockKeyboard.name == "lockkeyboard" && Command.builtins.contains(.lockKeyboard))
        let mac = Platform.$override.withValue(Platform(terms: .mac)) { Command.catalog([]) }
        let windows = Platform.$override.withValue(Platform(terms: .windows)) { Command.catalog([]) }
        #expect(mac.contains(.lockKeyboard), "\(mac.map(\.name))")
        #expect(!windows.contains { $0.name == "lockkeyboard" }, "\(windows.map(\.name))")
        #expect(windows == mac.filter { $0 != .lockKeyboard }, "\(windows.map(\.name))")
    }

    @Test(arguments: names, ["en", "zh-Hans", "zh-Hant"])
    func itsNamesMakeItTheFirstRowAndReturnLocks(typed: String, language: String) async throws {
        try await withInterfaceLanguage(language) {
            let host = host(language: language), note = "\(typed), \(language)"
            host.type("@" + typed)
            #expect(host.composer.oneAtRows.first == Self.lock && highlighted(host) == Self.lock,
                    "\(note): \(host.composer.oneAtRows.map(\.id))")
            let row = try #require(host.panel?.shown.rows.first, "\(note)")
            #expect(!["lock", "lockkeyboard", "@lockkeyboard"].contains(row.text.lowercased()), "\(note): \(row.text)")
            #expect(locks(host) == 0, "\(note): typing locks nothing")
            #expect(host.press(FakeHost.enter), "\(note)")
            expectLocked(host, note)
        }
    }

    @Test(arguments: [("en", "Lock Keyboard", ["clean", "hold", "mouse", "3seconds", "unlock"]),
                      ("zh-Hans", "锁住键盘", ["擦", "按住", "鼠标", "3秒", "解锁"])])
    func theRowShowsTheWholeNameAndWhatItIsFor(language: String, name: String, says: [String]) async throws {
        try await withInterfaceLanguage(language) {
            for typed in ["lock", "lock keyboard", "clean keyboard", "锁键盘", "clean", "keyboard", "键盘", ""] {
                let host = host(language: language), note = "\(typed), \(language)"
                host.type("@" + typed)
                let place = try #require(host.composer.oneAtRows.firstIndex(of: Self.lock), "\(note)")
                for _ in 0..<place { host.press(FakeHost.down) }
                let panel = try #require(host.panel, "\(note)")
                let row = panel.rows[try #require(panel.highlighted, "\(note)")]
                #expect(row.text == name, "\(note): \(row.text)")
                let comment = row.comment.lowercased().filter { !$0.isWhitespace }
                for word in says { #expect(comment.contains(word), "\(note), \(word): \(row.comment)") }
                #expect(!row.comment.contains("\n"), "\(note): \(row.comment)")
            }
        }
    }

    @Test(arguments: ["clean", "Clean", "keyboard", "键盘"])
    func aPartThatIsNotAboutLockingListsItButReturnDoesNotLock(typed: String) async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.type("@" + typed)
            #expect(host.composer.oneAtRows.contains(Self.lock), "\(typed): \(host.composer.oneAtRows.map(\.id))")
            expectNotTheDefault(typed, in: host)
        }
    }

    @Test func aPartChosenWithTheArrowsLocks() async throws {
        try await withInterfaceLanguage("en") {
            let host = host()
            host.type("@clean")
            let place = try #require(host.composer.oneAtRows.firstIndex(of: Self.lock))
            for _ in 0..<place { host.press(FakeHost.down) }
            try #require(highlighted(host) == Self.lock)
            host.press(FakeHost.enter)
            expectLocked(host, "clean, chosen")
        }
    }

    @Test(arguments: ["l", "lo", "loc", "L", "clean", "keyboard"], [false, true])
    func aFewLettersOrAnotherPartNeverMakeReturnLock(typed: String, chinese: Bool) async {
        await withInterfaceLanguage("en") {
            let host = host(chinese: chinese)
            host.type("@" + typed)
            host.press(FakeHost.enter)
            #expect(locks(host) == 0, "\(typed), chinese \(chinese): Return locked")
            guard !chinese else { return }
            let listed = self.host()
            listed.type("@" + typed)
            expectNotTheDefault(typed, in: listed)
        }
    }

    @Test(arguments: [("clean", "CleanMyMac"), ("clea", "CleanMyMac"), ("keyboard", "Keyboard Maestro")])
    func anAppThatMatchesAPartOfItsNameComesBeforeIt(typed: String, name: String) async throws {
        try await withInterfaceLanguage("en") {
            let app = SearchResult(name: name, path: "/Applications/\(name).app"), host = host(apps: [app])
            host.type("@" + typed)
            let rows = host.composer.oneAtRows
            let appPlace = try #require(rows.firstIndex(of: .open(app)), "\(typed): \(rows.map(\.id))")
            let lockPlace = try #require(rows.firstIndex(of: Self.lock), "\(typed): \(rows.map(\.id))")
            #expect(appPlace < lockPlace, "\(typed): \(rows.map(\.id))")
            expectNotTheDefault(typed, in: host)
            if typed != "keyboard" { #expect(host.opened == [app.path], "\(typed): \(host.opened)") }
        }
    }

    @Test(arguments: [("lock", "Lockdown Browser"), ("lock keyboard", "Lock Keyboard Pro"), ("clean keyboard", "Clean Keyboard Pro")])
    func itsOwnNameStaysFirstWhenAnAppMatchesIt(typed: String, name: String) async {
        await withInterfaceLanguage("en") {
            let app = SearchResult(name: name, path: "/Applications/\(name).app"), host = host(apps: [app])
            host.type("@" + typed)
            let rows = host.composer.oneAtRows
            #expect(rows.first == Self.lock && highlighted(host) == Self.lock, "\(typed): \(rows.map(\.id))")
            #expect(rows.contains(.open(app)), "\(typed): the app is still listed: \(rows.map(\.id))")
            host.press(FakeHost.enter)
            expectLocked(host, "\(typed) with \(name)")
        }
    }

    @Test(arguments: ["lock the door", "clean the kitchen"])
    func aSentenceThatStartsLikeItDoesNotListIt(typed: String) async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.type("@" + typed)
            #expect(!host.composer.oneAtRows.contains(Self.lock), "\(typed): \(host.composer.oneAtRows.map(\.id))")
            expectNotTheDefault(typed, in: host)
        }
    }

    @Test(arguments: [("suojianpan", "锁键盘"), ("suozhujianpan", "锁住键盘"), ("cajianpan", "擦键盘")])
    func pinyinLocksOnlyOnceTheWordsArePicked(letters: String, word: String) async throws {
        try await withInterfaceLanguage("zh-Hans") {
            let composing = host(chinese: true, language: "zh-Hans")
            composing.type("@" + letters)
            try #require(composing.composer.engineState.isComposing && composing.composer.oneAt?.text == word, "\(letters)")
            #expect(composing.press(FakeHost.enter))
            #expect(locks(composing) == 0, "\(letters): Return locked with the pinyin still composed")
            #expect(!composing.composer.engineState.isComposing && composing.composer.draft == "@" + letters,
                    "the letters go in: \(composing.composer.draft)")
            #expect(composing.document == Self.document, "\(composing.document)")

            let picked = host(chinese: true, language: "zh-Hans")
            picked.type("@" + letters + " ")
            try #require(!picked.composer.engineState.isComposing && picked.composer.draft == "@" + word, "\(picked.composer.draft)")
            #expect(highlighted(picked) == Self.lock, "\(word): \(picked.composer.oneAtRows.map(\.id))")
            #expect(locks(picked) == 0, "Space only picks")
            picked.press(FakeHost.enter)
            expectLocked(picked, word)
        }
    }

    @Test func pinyinForKeyboardAlonePickedDoesNotLock() async throws {
        try await withInterfaceLanguage("zh-Hans") {
            let host = host(chinese: true, language: "zh-Hans")
            host.type("@jianpan ")
            try #require(host.composer.draft == "@键盘", "\(host.composer.draft)")
            #expect(host.composer.oneAtRows.contains(Self.lock), "\(host.composer.oneAtRows.map(\.id))")
            expectNotTheDefault("键盘", in: host)
        }
    }

    @Test(arguments: ["lock", "lockkey", "lockkeyboard"], ["en", "zh-Hans"])
    func theLettersOfItsNameRunItWhileTypingChinese(letters: String, language: String) async throws {
        try await withInterfaceLanguage(language) {
            let host = host(chinese: true, language: language)
            host.type("@" + letters)
            try #require(host.composer.engineState.isComposing, "\(letters)")
            #expect(host.press(FakeHost.enter))
            expectLocked(host, "\(letters), \(language)")
        }
    }

    @Test(arguments: ["lock", "lock keyboard", "clean keyboard", "锁键盘"])
    func withTextSelectedItLeavesTheTextAndTheSelection(typed: String) async throws {
        try await withInterfaceLanguage("en") {
            let selected = "The board meets on Thursday.", host = host(selected: selected)
            host.type("@" + typed)
            try #require(host.composer.selection?.text == selected, "the premise: the selection is read")
            #expect(highlighted(host) == Self.lock, "\(typed): \(host.composer.oneAtRows.map(\.id))")
            host.press(FakeHost.enter)
            expectLocked(host, document: selected, typed)
            #expect(host.selection == 0..<(selected as NSString).length, "\(typed): still selected")
        }
    }

    @Test func onAPCTypingItsNameLocksNothing() async {
        await withInterfaceLanguage("en") {
            Rows.onPC {
                let host = host()
                host.type("@lock keyboard")
                #expect(!host.composer.oneAtRows.contains(Self.lock), "\(host.composer.oneAtRows.map(\.id))")
                expectNotTheDefault("lock keyboard", in: host)
            }
        }
    }

    @Test(arguments: ["clean", "clea", "keyboard", "键盘"], [false, true])
    func withoutAIAPartOfItsNameDoesNotLock(typed: String, anAppMatches: Bool) async {
        await withInterfaceLanguage("en") {
            let apps = anAppMatches ? [Rows.app("CleanMyMac")] : []
            for chinese in [false, true] {
                let host = host(chinese: chinese, apps: apps, noAI: true)
                host.type("@" + typed)
                for time in 1...2 {
                    host.press(FakeHost.enter)
                    #expect(locks(host) == 0, "\(typed), chinese \(chinese), app \(anAppMatches): Return \(time) locked")
                }
            }
        }
    }

    @Test func withoutAIPinyinForKeyboardPickedDoesNotLock() async throws {
        try await withInterfaceLanguage("zh-Hans") {
            let host = host(chinese: true, language: "zh-Hans", noAI: true)
            host.type("@jianpan ")
            try #require(host.composer.draft == "@键盘", "\(host.composer.draft)")
            host.press(FakeHost.enter)
            #expect(locks(host) == 0, "Return locked")
        }
    }

    @Test(arguments: ["lock", "lock keyboard", "clean keyboard", "锁键盘"], [false, true])
    func withoutAIItsNamesStillLock(typed: String, anAppMatches: Bool) async {
        await withInterfaceLanguage("en") {
            let host = host(apps: anAppMatches ? [Rows.app("Lockdown Browser")] : [], noAI: true)
            host.type("@" + typed)
            #expect(highlighted(host) == Self.lock, "\(typed): \(host.composer.oneAtRows.map(\.id))")
            host.press(FakeHost.enter)
            expectLocked(host, "\(typed), app \(anAppMatches)")
        }
    }

    @Test(arguments: Voice.VoiceStart.allCases, ["lo", "keyboard", "lock", "lockkeyboard", "lock keyboard", "clean", "锁键盘"])
    func startingVoiceInputNeverLocks(start: Voice.VoiceStart, typed: String) async {
        await withInterfaceLanguage("en") {
            for chinese in [false, true] {
                let rig = Voice.Rig(chinese: chinese), note = "\(typed), \(start), chinese \(chinese)"
                rig.host.type("@" + typed)
                rig.startVoice(start)
                #expect(rig.starts == 1 && rig.host.composer.voice.isListening, "\(note): \(rig.host.platformActions)")
                #expect(locks(rig.host) == 0, "\(note): the voice key locked")
                rig.wait(1)
                rig.releaseVoiceKey()
                #expect(locks(rig.host) == 0, "\(note): letting go of the voice key locked")
            }
        }
    }

    @Test(arguments: Voice.VoiceStart.allCases)
    func startingVoiceInputOnItsChosenRowDoesNotLock(start: Voice.VoiceStart) async throws {
        try await withInterfaceLanguage("en") {
            for chinese in [false, true] {
                let rig = Voice.Rig(chinese: chinese)
                rig.host.type("@")
                rig.highlight(try #require(rig.host.composer.oneAtRows.firstIndex(of: Self.lock)))
                rig.startVoice(start)
                #expect(rig.starts == 1 && rig.host.composer.voice.isListening, "chinese \(chinese): \(rig.host.platformActions)")
                #expect(locks(rig.host) == 0, "chinese \(chinese)")
            }
        }
    }

    @Test(arguments: [1, 20, 500], [false, true])
    func usingItOftenNeverMakesItTheFirstRowOfTheBareList(times: Int, noAI: Bool) async {
        await withInterfaceLanguage("en") {
            var usage = CommandUsage()
            for _ in 0..<times { usage.record("lockkeyboard", in: Rows.editor) }
            for chinese in [false, true] {
                for selected in [nil, "The board meets on Thursday."] {
                    let host = host(chinese: chinese, selected: selected, noAI: noAI, used: Locked(initialState: usage))
                    let note = "chinese \(chinese), selection \(selected != nil)"
                    host.type("@")
                    if selected == nil { #expect(host.composer.oneAtRows.contains(Self.lock), "\(note): still listed") }
                    #expect(!host.composer.oneAtRows.isEmpty, "\(note)")
                    expectNotTheDefault(note, in: host)
                }
            }
        }
    }

    @Test func lockingAgainAndAgainLeavesTheBareListsFirstRow() async {
        await withInterfaceLanguage("en") {
            let host = host()
            for _ in 0..<5 {
                host.type("@lock")
                host.press(FakeHost.enter)
            }
            #expect(locks(host) == 5, "the premise: \(host.platformActions)")
            host.type("@")
            #expect(host.composer.oneAtRows.first != Self.lock, "\(host.composer.oneAtRows.map(\.id))")
            host.press(FakeHost.enter)
            #expect(locks(host) == 5, "Return on the bare list locked")
        }
    }

    @Test func onAPCItsNameIsFreeForTheUsersOwnCommand() async throws {
        let own = CustomCommand(name: "lockkeyboard", type: .prompt, prompt: "x")
        let script = ScriptCommand(file: URL(fileURLWithPath: "/tmp/keyboard-lock/lockkeyboard.sh"), name: "lockkeyboard")
        #expect(own.problem(among: []) == .nameTaken, "on a Mac it is the built-in's")
        try await withInterfaceLanguage("en") {
            try Rows.onPC {
                #expect(own.problem(among: []) == nil, "\(String(describing: own.problem(among: [])))")
                #expect(Config.default.aiCommandProblem(own, editing: nil) == nil)
                #expect(Command.catalog([own]).filter { $0.name == own.name }.map(\.custom) == [own])
                #expect(Command.catalog([], scripts: [script]).contains { $0.script == script })
                #expect(Command.hiddenScripts([script], custom: []).isEmpty)

                var config = Config.default
                config.customCommands = [own]
                #expect(!config.isBuiltinName(own.name))
                let renamed = config.freeBuiltinNames(taken: [])
                #expect(renamed.isEmpty && config.customCommands == [own], "\(config.customCommands.map(\.name))")

                let host = Rows().host(custom: [own.name])
                host.type("@" + own.name)
                let offered = try #require(host.composer.commands.first { $0.name == own.name })
                #expect(offered.custom == own && host.composer.oneAtRows.first == .command(offered),
                        "\(host.composer.oneAtRows.map(\.id))")
                host.press(FakeHost.enter)
                #expect(host.composer.draftCommand == offered && locks(host) == 0, "\(host.composer.draft)")
            }
        }
    }
}
