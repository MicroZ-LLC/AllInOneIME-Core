import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension LettersAsTypedTests {
    @Test func nothingIsKeptWhereTheInputMethodDoesntLearn() async {
        await withInterfaceLanguage("en") {
            let store = Self.store()
            var secure = false
            let anywhere = host(store: store, secure: { secure })
            for _ in 0..<2 {
                anywhere.type("xswl")
                secure = true
                anywhere.press(FakeHost.enter)
                secure = false
            }
            let password = host(store: store)
            (password.readsWhatIsWanted, password.passwordField) = (true, true)
            putInAsTyped("xswl", password, times: 2)
            let terminal = host(store: store)
            terminal.terminal = true
            terminal.focus()
            putInAsTyped("xswl", terminal, times: 2)
            let vault = host(store: store)
            vault.app = "com.1password.1password"
            vault.focus()
            putInAsTyped("xswl", vault, times: 2)
            var noAI = Self.settings
            noAI.appProfiles["com.example.editor"] = AppProfile(noAI: true)
            putInAsTyped("xswl", host(noAI, store: store), times: 2)
            var off = Self.settings
            off.learnsEnglishWords = false
            putInAsTyped("xswl", host(off, store: store), times: 2)
            var hidden = Self.settings
            hidden.redaction.customWords = ["xswl"]
            putInAsTyped("xswl", host(hidden, store: store), times: 2)
            putInAsTyped("xswl", host(store: store, valid: { false }), times: 2)
            #expect(!store.keepsAnything)
        }
    }

    @Test func aPickWhereTheInputMethodDoesntLearnChangesNoOrder() async {
        await withInterfaceLanguage("en") {
            let store = Self.store()
            putInAsTyped("xswl", host(store: store), times: 2)
            let terminal = host(store: store)
            terminal.terminal = true
            terminal.focus()
            let vault = host(store: store)
            vault.app = "com.1password.1password"
            vault.focus()
            var noAI = Self.settings
            noAI.appProfiles["com.example.editor"] = AppProfile(noAI: true)
            var off = Self.settings
            off.learnsEnglishWords = false
            let places = [terminal, vault, host(noAI, store: store), host(off, store: store), host(store: store, valid: { false })]
            for (number, place) in places.enumerated() {
                #expect(offered("xswl", place) == ["笑死我了", "像素文理"], "place \(number)")
                pick(1, for: "xswl", place)
                #expect(store.asTyped("xswl")?.place == .first, "place \(number)")
            }
            pick(2, for: "xswl", host(store: store))
            #expect(store.asTyped("xswl")?.place == .afterTheFirst)
        }
    }

    @Test func aPickInAPasswordFieldChangesNoOrder() async {
        await withInterfaceLanguage("en") {
            let password = FieldAnswer()
            let host = host(secure: { password.known })
            putInAsTyped("xswl", host, times: 2)
            host.type("xswl")
            password.known = true
            host.press(k("2"))
            #expect(host.document.hasSuffix("笑死我了"), "\(host.document)")
            password.known = false
            #expect(offered("xswl", host).first == "xswl")
        }
    }

    @Test func theRowsStayWhereTheyAreWhileTheLettersAreTyped() async {
        await withInterfaceLanguage("en") {
            let store = Self.store(), field = FieldAnswer()
            putInAsTyped("xswl", host(store: store), times: 2)
            let host = host(store: store, valid: { field.known })
            host.type("xswl")
            field.known = true
            #expect(host.press(k("1")) && host.document == "笑死我了", "\(host.document)")
            #expect(offered("xswl", host) == ["笑死我了", "xswl", "像素文理"])
        }
    }

    @Test func withLearningTurnedOffTheOrderIsLibrimes() async {
        await withInterfaceLanguage("en") {
            let store = Self.store()
            putInAsTyped("xswl", host(store: store), times: 2)
            var off = Self.settings
            off.learnsEnglishWords = false
            #expect(offered("xswl", host(off, store: store)) == ["笑死我了", "像素文理"])
            #expect(offered("xswl", host(store: store)).first == "xswl")
        }
    }

    @Test func onlyLettersPutFirstAreWrittenDown() async throws {
        let file = TestScratch.temporary("letters-once-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try await withInterfaceLanguage("en") {
            let store = Self.store(file)
            let host = host(store: store)
            func written() throws -> String {
                store.turnTyposOff(in: "com.example.\(UUID().uuidString)")
                #expect(store.flush())
                return try String(contentsOf: file, encoding: .utf8)
            }
            putInAsTyped("xswl", host)
            let once = try written()
            putInAsTyped("xswl", host)
            let twice = try written()
            pick(2, for: "xswl", host)
            let chinese = try written()
            #expect(!once.contains("xswl") && twice.contains("xswl") && !chinese.contains("xswl"))
        }
    }

    @Test func theOrderOutlivesARestart() async throws {
        let file = TestScratch.temporary("letters-as-typed-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try await withInterfaceLanguage("en") {
            let store = Self.store(file)
            putInAsTyped("xswl", host(store: store), times: 2)
            #expect(store.flush())
            #expect(offered("xswl", host(store: Self.store(file))) == ["xswl", "笑死我了", "像素文理"])
            try Data(#"{"lettersAsTyped":{"xswl":"yes"},"switchHints":{"a":1}}"#.utf8).write(to: file)
            #expect(Self.store(file).keepsAnything && Self.store(file).asTyped("xswl") == nil)
        }
    }

    @Test(arguments: [true, false])
    func forgottenInTheSettings(_ everything: Bool) async throws {
        let file = TestScratch.temporary("letters-forgotten-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try await withInterfaceLanguage("en") {
            let store = Self.store(file)
            let host = host(store: store)
            putInAsTyped("xswl", host, times: 2)
            putInAsTyped("wsm", host)
            #expect(store.lettersAsTypedCount == 2 && store.flush())
            #expect(LearnedStore.lettersAsTypedText(2) == "Letters you put in as typed (such as xswl): 2")
            if everything { store.forgetAll() } else { store.forgetLettersAsTyped() }
            #expect(store.flush() && store.lettersAsTypedCount == 0)
            let left = try String(contentsOf: file, encoding: .utf8)
            #expect(!left.contains("xswl"))
            #expect(offered("xswl", host) == ["笑死我了", "像素文理"])
        }
    }

    @Test func removedOnceTheyArentOfferedAgainAndTheSettingsNeverHoldThem() async throws {
        let file = TestScratch.temporary("letters-removed-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store(file)
            let host = host(kept: kept, store: store)
            putInAsTyped("xswl", host, times: 2)
            host.type("xswl")
            #expect(host.press(DeleteKeys.controlForwardDelete))
            host.press(FakeHost.escape)
            #expect(kept.removed.isEmpty, "iCloud syncs the settings: \(kept.removed)")
            #expect(offered("xswl", host) == ["笑死我了", "像素文理"])
            putInAsTyped("xswl", host, times: 3)
            #expect(offered("xswl", host) == ["笑死我了", "像素文理"])
            #expect(store.flush())
            let later = Self.store(file)
            #expect(later.asTyped("xswl")?.place == .never)
            let restarted = self.host(store: later)
            putInAsTyped("xswl", restarted, times: 3)
            #expect(offered("xswl", restarted) == ["笑死我了", "像素文理"])
            later.forgetLettersAsTyped()
            #expect(later.flush())
            let left = try String(contentsOf: file, encoding: .utf8)
            #expect(!left.contains("xswl"))
            putInAsTyped("xswl", restarted)
            #expect(offered("xswl", restarted) == ["笑死我了", "xswl", "像素文理"])
        }
    }

    @Test func forgottenAfterTheRemovalTheyAreLearnedAgainInTheSameField() async {
        await withInterfaceLanguage("en") {
            let store = Self.store()
            let host = host(store: store)
            putInAsTyped("xswl", host, times: 2)
            host.type("xswl")
            #expect(host.press(DeleteKeys.controlForwardDelete))
            host.press(FakeHost.escape)
            #expect(offered("xswl", host) == ["笑死我了", "像素文理"])
            store.forgetLettersAsTyped()
            #expect(offered("xswl", host) == ["笑死我了", "像素文理"])
            putInAsTyped("xswl", host, times: 2)
            #expect(offered("xswl", host) == ["xswl", "笑死我了", "像素文理"])
        }
    }

    @Test func aFileWithoutTheLaterFieldsIsRead() throws {
        let file = Data(#"{"inARow": 2, "last": 0}"#.utf8)
        #expect(try JSONDecoder().decode(LettersAsTyped.self, from: file).place == .first)
    }

    @Test func aRowTheLettersHaveNoPlaceInIsRemovedAsAnyCandidate() async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            store.typedAsLetters("css")
            let host = host(kept: kept, store: store)
            host.type("css")
            host.session.englishWords?.lettersPlaced = nil
            host.session.removeCandidate("css")
            #expect(kept.removed == ["css"] && store.asTyped("css") == nil, "\(kept.removed)")
        }
    }

    @Test func aCountOutOfRangeInTheFileIsHarmless() {
        let store = Self.store()
        store.contents.withLock { $0.lettersAsTyped["xswl"] = LettersAsTyped(inARow: .max, last: Date()) }
        store.typedAsLetters("xswl")
        #expect(store.asTyped("xswl")?.inARow == LettersAsTyped.firstAfter)
    }

    @Test func removingAWordTheDictionaryHasStaysOffTheSettingsToo() async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            let host = host(kept: kept, store: store)
            putInAsTyped("css", host, times: 2)
            host.type("css")
            #expect(host.press(DeleteKeys.controlForwardDelete))
            host.press(FakeHost.escape)
            #expect(kept.removed.isEmpty && store.asTyped("css")?.place == .never, "\(kept.removed)")
            #expect(offered("css", host) == ["测试时", "粗俗说"])
            let terminal = self.host(store: store)
            terminal.terminal = true
            terminal.focus()
            #expect(!offered("css", terminal).contains("css"))
            #expect(terminal.session.englishWords?.lettersAsTyped?("css")?.place == .never, "where nothing is learned too")
        }
    }

    @Test func aWordOfTheUsersOwnIsRemovedAsAnyCandidateAndOfferedOnceAdded() async {
        await withInterfaceLanguage("en") {
            var config = Self.settings
            config.englishWords = ["xswl"]
            config.candidateLayout = .vertical
            let kept = Kept(), store = Self.store()
            store.neverOffer("xswl")
            let host = host(config, kept: kept, store: store)
            #expect(offered("xswl", host).contains("xswl"))
            host.type("xswl")
            #expect(host.press(FakeHost.down) && host.press(DeleteKeys.controlForwardDelete))
            host.press(FakeHost.escape)
            #expect(kept.removed == ["xswl"] && store.asTyped("xswl") == nil, "\(kept.removed)")
        }
    }

    @Test func removingAnotherSpellingIsRemovingThatCandidate() async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            let host = host(kept: kept, store: store)
            putInAsTyped("gpt", host)
            #expect(offered("gpt", host) == ["GPT", "gpt", "公平贴"])
            host.type("gpt")
            #expect(host.press(DeleteKeys.controlForwardDelete))
            host.press(FakeHost.escape)
            #expect(kept.removed == ["GPT"] && store.asTyped("gpt") == nil, "\(kept.removed)")
        }
    }

    @Test func lettersOfAWordInAnotherSpellingAreRemovedHereOnly() async {
        await withInterfaceLanguage("en") {
            var config = Self.settings
            config.englishWords = ["XSWL"]
            let kept = Kept(), store = Self.store()
            let host = host(config, kept: kept, store: store)
            putInAsTyped("xswl", host, times: 2)
            host.type("xswl")
            #expect(host.press(DeleteKeys.controlForwardDelete))
            host.press(FakeHost.escape)
            #expect(kept.removed.isEmpty && store.asTyped("xswl")?.place == .never, "\(kept.removed)")
            host.focus()
            #expect(offered("xswl", host) == ["笑死我了", "XSWL", "像素文理"])
        }
    }

    @Test func lettersStillShownAfterForgettingThemAreRemovedHereOnly() async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            let host = host(kept: kept, store: store)
            putInAsTyped("xswl", host, times: 2)
            host.type("xswl")
            store.forgetLettersAsTyped()
            #expect(host.press(DeleteKeys.controlForwardDelete))
            #expect(kept.removed.isEmpty && store.asTyped("xswl")?.place == .never, "\(kept.removed)")
        }
    }

    @Test(arguments: [true, false])
    func onLaterPagesLibrimesRowOfTheLettersIsLeftOut(_ removed: Bool) {
        let base = PagesEngine(["css": ["测", "试", "时", "粗", "俗", "css", "从"]])
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 2, last: Date(), removed: removed) }
        Self.type("css", engine)
        func shown() -> [String] { engine.snapshot().candidates.map(\.text) }
        #expect(shown() == (removed ? [] : ["css"]) + ["测", "试", "时", "粗", "俗"])
        #expect(engine.processKey(RimeKey.pageDown, mask: 0) && shown() == ["从"])
        base.pages["css"] = ["测", "试", "时", "粗", "俗", "css"]
        engine.clearComposition()
        _ = engine.snapshot()
        Self.type("css", engine)
        let first = shown()
        #expect(engine.processKey(RimeKey.pageDown, mask: 0) && shown() == first && !first.isEmpty, "never an empty page")
    }

    @Test func aTapOfShiftPutsThemInAsReturnDoes() async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            let host = host(kept: kept, store: store)
            func tapShift(at time: TimeInterval) {
                host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: time))
                host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: time + 0.1))
            }
            for count in 1...2 {
                host.type("xswl")
                tapShift(at: Double(count) * 100)
                #expect(host.document.hasSuffix("xswl") && store.asTyped("xswl")?.inARow == count, "\(host.document)")
                tapShift(at: Double(count) * 100 + 50)
            }
            for count in 3...5 {
                host.type("zorblax")
                tapShift(at: Double(count) * 100)
                tapShift(at: Double(count) * 100 + 50)
            }
            #expect(kept.words.isEmpty, "\(kept.words)")
        }
    }

    @Test(arguments: [".NET", "NET", "net++"])
    func removingAnotherRowLeavesTheLettersRemoved(_ other: String) async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            store.neverOffer("net")
            let host = host(kept: kept, store: store)
            host.type("net")
            host.session.removeCandidate(other)
            #expect(kept.removed == [other] && store.asTyped("net")?.place == .never, "\(kept.removed)")
        }
    }

    @Test func removedLettersStayAwayWithAnotherSpellingRemovedToo() {
        let base = FakeEngine()
        base.dictionary = ["css": ["测试时", "CSS", "css"]]
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]), removedCandidates: ["CSS"])
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 0, last: Date(), removed: true) }
        Self.type("css", engine)
        #expect(engine.snapshot().candidates.map(\.text) == ["测试时"])
    }

    @Test func whatEndingTheCompositionPutsInCountsOnce() async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            let host = host(kept: kept, store: store)
            func endTheComposition(_ letters: String) -> String? {
                host.type(letters)
                defer { host.press(FakeHost.escape) }
                return host.session.englishWords?.commitComposition()
            }
            putInAsTyped("xswl", host)
            #expect(endTheComposition("xswl") == "笑死我了" && store.asTyped("xswl")?.inARow == 0)
            putInAsTyped("xswl", host)
            #expect(store.asTyped("xswl")?.inARow == 1)
            putInAsTyped("xswl", host)
            #expect(endTheComposition("xswl") == " xswl" && store.asTyped("xswl")?.place == .first)
            for _ in 0..<3 { _ = endTheComposition("zorblax") }
            #expect(kept.words.isEmpty, "\(kept.words)")
        }
    }

    @Test func nothingMoreIsRememberedOfRemovedLetters() {
        let store = Self.store()
        store.neverOffer("xswl", at: Date(timeIntervalSince1970: 0))
        let removed = store.asTyped("xswl")
        store.typedAsLetters("xswl")
        store.otherPicked(for: "xswl")
        #expect(store.asTyped("xswl") == removed && removed?.place == .never)
    }

    @Test func removedLettersOutlastTheLatest() {
        let store = Self.store()
        store.neverOffer("xswl", at: Date(timeIntervalSince1970: 0))
        for number in 0...LearnedStore.lettersKept {
            store.typedAsLetters("w\(number)", at: Date(timeIntervalSince1970: Double(number + 1)))
        }
        #expect(store.asTyped("xswl")?.place == .never && store.asTyped("w0") == nil)
        #expect(store.lettersAsTypedCount == LearnedStore.lettersKept + 1)
    }

    @Test func manyRemovedLettersLeaveRoomForNewOnes() {
        let store = Self.store()
        for number in 0...LearnedStore.lettersKept {
            store.neverOffer("w\(number)", at: Date(timeIntervalSince1970: Double(number)))
        }
        #expect(store.lettersAsTypedCount == LearnedStore.lettersKept && store.asTyped("w0") == nil)
        for _ in 0..<2 { store.typedAsLetters("xswl", at: Date(timeIntervalSince1970: 0)) }
        #expect(store.asTyped("xswl")?.place == .first)
    }

    @Test func theLatestAreKept() {
        let store = Self.store()
        for at in 0..<LearnedStore.lettersKept {
            store.typedAsLetters("word\(at)", at: Date(timeIntervalSince1970: Double(at)))
        }
        store.typedAsLetters("word0", at: Date(timeIntervalSince1970: 1000))
        store.typedAsLetters("more", at: Date(timeIntervalSince1970: 1001))
        #expect(store.lettersAsTypedCount == LearnedStore.lettersKept)
        #expect(store.asTyped("word0")?.place == .first && store.asTyped("word1") == nil && store.asTyped("more")?.place == .offered)
    }
}
