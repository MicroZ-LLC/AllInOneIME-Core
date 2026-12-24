import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum DeleteKeys {
    static let controlForwardDelete = KeyEvent(keyCode: VirtualKey.forwardDelete, characters: "\u{F728}", modifiers: .control)
    static let forwardDelete = KeyEvent(keyCode: VirtualKey.forwardDelete, characters: "\u{F728}")
    static let shiftForwardDelete = KeyEvent(keyCode: VirtualKey.forwardDelete, characters: "\u{F728}", modifiers: .shift)
    static let controlBackspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .control)
}

struct DeleteCandidateTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(ch == "@" ? at : ch == " " ? spaceKey : k(String(ch))) }
    }

    func texts(_ c: Composer) -> [String] { c.engineState.candidates.map(\.text) }

    @Test func aRowsCandidateIsRemovedAndNothingCommitted() {
        let engine = FakeEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        type("nihao", c)
        #expect(texts(c) == ["你好", "拟好"])
        let effects = c.deleteCandidate(index: 0)
        #expect(engine.deleted == [0])
        #expect(commits(effects).isEmpty, "nothing committed: \(effects)")
        #expect(c.engineState.isComposing && engine.input == "nihao" && c.markedText == "nihao", "the letters stay (\(c.markedText))")
        #expect(texts(c) == ["拟好"], "\(texts(c))")
        #expect(effects.contains(.updateMarkedText) && effects.contains(.showPanel) && effects.contains(.candidateRemoved("你好")),
                "\(effects)")
        #expect(c.removedCandidates == ["你好"])
        #expect(c.deleteCandidate(index: 1).isEmpty && engine.deleted == [0])
        let past = c.deleteCandidate(index: 7)
        #expect(past.isEmpty && commits(past).isEmpty && c.engineState.isComposing && engine.input == "nihao")
        _ = c.handleKeyDown(escKey)
        type("wo", c)
        #expect(c.deleteCandidate(index: 1).contains(.candidateRemoved("窝")) && engine.deleted == [0, 1], "\(engine.deleted)")
        #expect(texts(c) == ["我"] && c.removedCandidates == ["你好", "窝"])
    }

    @Test func inACommandsText() {
        let engine = FakeEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        type("@imp", c)
        _ = c.handleKeyDown(tab)
        type("nihao", c)
        let draft = c.draft
        let effects = c.deleteCandidate(index: 1)
        #expect(engine.deleted == [1] && commits(effects).isEmpty)
        #expect(c.draft == draft && c.engineState.isComposing && engine.input == "nihao", "\(c.draft)")
    }

    @Test func controlForwardDeleteDeletesTheHighlightedOne() {
        let engine = FakeEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        type("nihao", c)
        _ = c.handleKeyDown(downKey)
        #expect(c.engineState.highlighted == 1)
        let keysBefore = engine.keys.count
        let response = c.handleKeyDown(DeleteKeys.controlForwardDelete)
        #expect(response.handled, "consumed")
        #expect(engine.deleted == [1], "the highlighted one: \(engine.deleted)")
        #expect(engine.keys.count == keysBefore, "librime never had the key")
        #expect(commits(response).isEmpty && c.engineState.isComposing && engine.input == "nihao")
        let capsLock = KeyEvent(keyCode: VirtualKey.forwardDelete, characters: "\u{F728}", modifiers: [.control, .capsLock])
        #expect(c.handleKeyDown(capsLock).handled && engine.deleted == [1, 0], "\(engine.deleted)")
    }

    @Test func withNothingComposedControlForwardDeleteIsTheApps() {
        let engine = FakeEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        #expect(!c.handleKeyDown(DeleteKeys.controlForwardDelete).handled)
        #expect(c.deleteCandidate(index: 0).isEmpty)
        type("nihao", c)
        #expect(commits(c.handleKeyDown(spaceKey)) == ["你好"] && !c.isComposing)
        #expect(!c.handleKeyDown(DeleteKeys.controlForwardDelete).handled)
        #expect(c.deleteCandidate(index: 0).isEmpty)
        #expect(engine.deleted.isEmpty, "\(engine.deleted)")
    }

    @Test func otherDeleteKeysAreNoDelete() {
        let engine = FakeEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        type("nihao", c)
        _ = c.handleKeyDown(DeleteKeys.forwardDelete)
        _ = c.handleKeyDown(DeleteKeys.shiftForwardDelete)
        #expect(engine.deleted.isEmpty && c.engineState.isComposing, "\(engine.deleted)")
        _ = c.handleKeyDown(DeleteKeys.controlBackspace)
        #expect(engine.deleted.isEmpty, "\(engine.deleted)")
    }

    @Test func englishWordsAmongTheCandidatesAreRemovedToo() {
        let base = FakeEngine()
        base.dictionary["xiaomi"] = ["小米", "小蜜", "晓米"]
        let mixed = EnglishWordsEngine(base: base, dictionary: EnglishDictionary(["hello"]), words: ["Xiaomi"])
        let c = Composer(engine: mixed, actionKey: .enter)
        type("xiaomi", c)
        #expect(texts(c) == ["小米", "Xiaomi", "小蜜", "晓米"], "\(texts(c))")
        let row = c.deleteCandidate(index: 2)
        #expect(row.contains(.candidateRemoved("小蜜")) && base.deleted == [1] && commits(row).isEmpty, "\(base.deleted)")
        #expect(texts(c) == ["小米", "Xiaomi", "晓米"], "\(texts(c))")
        let word = c.deleteCandidate(index: 1)
        #expect(word.contains(.candidateRemoved("Xiaomi")) && base.deleted == [1], "the engine isn't told: \(base.deleted)")
        #expect(texts(c) == ["小米", "晓米"] && commits(word).isEmpty && c.engineState.isComposing && base.input == "xiaomi",
                "\(texts(c))")
        #expect(c.removedCandidates == ["小蜜", "Xiaomi"])
        _ = c.deleteCandidate(index: 0)
        #expect(base.deleted == [1, 0] && texts(c) == ["晓米"], "\(base.deleted) \(texts(c))")
        mixed.words = ["xiaomi", "XIAOMI"]
        _ = c.handleKeyDown(escKey)
        type("xiaomi", c)
        #expect(texts(c) == ["晓米"], "\(texts(c))")

        let other = FakeEngine()
        other.dictionary["bedrock"] = ["被的rock", "北的rock"]
        let d = Composer(engine: EnglishWordsEngine(base: other, dictionary: EnglishDictionary(["hello"]), words: ["Bedrock"]),
                         actionKey: .enter)
        type("bedrock", d)
        #expect(texts(d) == ["Bedrock", "被的rock", "北的rock"] && d.engineState.highlighted == 0, "\(texts(d))")
        let first = d.handleKeyDown(DeleteKeys.controlForwardDelete)
        #expect(first.handled && first.effects.contains(.candidateRemoved("Bedrock")) && other.deleted.isEmpty, "\(first.effects)")
        #expect(texts(d) == ["被的rock", "北的rock"] && d.engineState.highlighted == 0 && d.engineState.isComposing, "\(texts(d))")
        _ = d.handleKeyDown(downKey)
        #expect(d.engineState.highlighted == 1, "\(d.engineState.highlighted)")
        let second = d.handleKeyDown(DeleteKeys.controlForwardDelete)
        #expect(second.handled && second.effects.contains(.candidateRemoved("北的rock")) && other.deleted == [1],
                "the engine's second: \(other.deleted)")
        #expect(texts(d) == ["被的rock"] && commits(d.handleKeyDown(spaceKey)) == ["被的rock"])
    }

    @Test func levelTwosResultsAreNone() {
        let engine = FakeEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        type("@imp", c)
        _ = c.handleKeyDown(tab)
        type("nihao", c)
        _ = c.handleKeyDown(spaceKey)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("```drafts\nHi.\n---\nHello.\n```")]), isFinal: true, id: 1)
        let choices = c.choices.map(\.text)
        #expect(choices.count == 3 && c.isLevelTwo, "\(choices)")
        for index in choices.indices { #expect(c.deleteCandidate(index: index).isEmpty) }
        #expect(c.choices.map(\.text) == choices && c.isLevelTwo)
        _ = c.handleKeyDown(DeleteKeys.controlForwardDelete)
        #expect(engine.deleted.isEmpty && c.removedCandidates.isEmpty, "\(engine.deleted)")
    }

    @Test func theCommandListIsNone() {
        let engine = FakeEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        type("@", c)
        #expect(c.paletteQuery != nil)
        let (draft, visible) = (c.draft, c.paletteVisible.map(\.name))
        #expect(c.deleteCandidate(index: 1).isEmpty)
        #expect(c.draft == draft && c.paletteVisible.map(\.name) == visible)
        _ = c.handleKeyDown(DeleteKeys.controlForwardDelete)
        #expect(engine.deleted.isEmpty, "\(engine.deleted)")
    }

    @Test func oneAtsRowsAreNone() {
        let engine = FakeEngine()
        engine.dictionary["nihao"] = ["你好", "拟好", "泥好"]
        let c = Composer(engine: engine, actionKey: .enter)
        type("@nihao", c)
        #expect(c.oneAt?.text == "你好" && c.engineState.isComposing && c.oneAtRows.count >= 3,
                "\(String(describing: c.oneAt)) \(c.oneAtRows.map(\.id))")
        let draft = c.draft
        let effects = c.deleteCandidate(index: 2)
        #expect(effects.isEmpty, "\(effects)")
        #expect(engine.deleted.isEmpty && c.removedCandidates.isEmpty, "\(engine.deleted) \(c.removedCandidates)")
        #expect(texts(c) == ["你好", "拟好", "泥好"] && c.oneAt?.text == "你好" && c.draft == draft, "\(texts(c)) \(c.draft)")
        let key = c.handleKeyDown(DeleteKeys.controlForwardDelete)
        #expect(key.handled && key.effects.contains(.candidateRemoved("你好")) && engine.deleted == [0], "\(engine.deleted)")
        #expect(texts(c) == ["拟好", "泥好"] && c.oneAt?.text == "拟好" && c.removedCandidates == ["你好"], "\(texts(c))")
        #expect(commits(key).isEmpty && c.engineState.isComposing && engine.input == "nihao")

        let other = FakeEngine()
        other.dictionary["nihao"] = ["你好", "拟好", "泥好"]
        let d = Composer(engine: other, actionKey: .enter)
        type("nihao", d)
        #expect(d.oneAt == nil)
        #expect(d.deleteCandidate(index: 2).contains(.candidateRemoved("泥好")) && other.deleted == [2], "\(other.deleted)")
        #expect(texts(d) == ["你好", "拟好"] && d.removedCandidates == ["泥好"], "\(texts(d))")
    }

    @Test func nothingWhileListening() {
        let engine = FakeEngine()
        let c = Composer(engine: engine, voiceEnabled: true, actionKey: .enter)
        type("@imp", c)
        _ = c.handleKeyDown(tab)
        type("nihao", c)
        _ = c.handleFlagsChanged(keyCode: VirtualKey.function, modifiers: .function, timestamp: 0)
        _ = c.voiceHoldElapsed()
        #expect(c.voice != .off)
        #expect(c.deleteCandidate(index: 0).isEmpty && engine.deleted.isEmpty, "\(engine.deleted)")
    }
}

@Suite(.serialized)
struct DeleteCandidateSessionTests {
    final class Settings: @unchecked Sendable {
        var config: Config
        init() {
            config = .default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
            config.setOrder([OutputLanguage.english, .chinese])
            config.claudeInBackground = false
        }
    }

    func host(_ engine: FakeEngine, history: [String] = []) -> FakeHost {
        let settings = Settings()
        var services = SessionServices(loadSettings: { settings.config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        let host = FakeHost(services: services)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        host.clipboardNow = now
        host.clipboardHistory = history.enumerated().map { ClipboardHistoryItem(text: $1, copiedAt: now - 300 - Double($0) * 60) }
        host.clipboard = history.first.map(ClipboardContent.text) ?? .none
        host.keepClipboardHistory()
        host.focus()
        return host
    }

    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    func texts(_ host: FakeHost) -> [String] { host.panel?.rows.map(\.text) ?? [] }

    @Test func aRightClickedRowsCandidateIsRemoved() async {
        await inEnglish {
            let engine = FakeEngine()
            let host = host(engine)
            host.type("nihao")
            #expect(texts(host) == ["你好", "拟好"] && host.panel?.rows.map(\.choice) == [0, 1], "\(texts(host))")
            host.send(.delete(1))
            #expect(engine.deleted == [1], "\(engine.deleted)")
            #expect(host.document.isEmpty && host.preedit == "nihao", "nothing committed (\(host.document)), the letters marked (\(host.preedit))")
            #expect(texts(host) == ["你好"] && host.panel?.rows.map(\.choice) == [0], "the panel laid out again without it: \(texts(host))")
            host.send(.delete(1))
            host.send(.delete(5))
            #expect(engine.deleted == [1] && host.document.isEmpty && host.preedit == "nihao")
            host.send(.pick(0))
            #expect(host.document == "你好" && host.preedit.isEmpty, "\(host.document)")
            host.type("nihao")
            #expect(texts(host) == ["你好"], "\(texts(host))")
            host.send(.delete(0))
            #expect(engine.deleted == [1, 0] && host.document == "你好" && host.preedit == "nihao", "\(engine.deleted)")
        }
    }

    @Test func controlForwardDeleteIsTakenWhileComposing() async {
        await inEnglish {
            let engine = FakeEngine()
            let host = host(engine)
            #expect(!host.press(DeleteKeys.controlForwardDelete), "nothing composed: the app's")
            host.type("nihao")
            host.press(host.composer.horizontalCandidates ? FakeHost.right : FakeHost.down)
            #expect(host.composer.engineState.highlighted == 1 && host.panel?.highlighted == 1)
            #expect(host.press(DeleteKeys.controlForwardDelete), "taken: the app never has it")
            #expect(engine.deleted == [1] && host.document.isEmpty && host.preedit == "nihao", "\(engine.deleted) \(host.document)")
            #expect(texts(host) == ["你好"] && host.panel?.highlighted == 0, "\(texts(host))")
            host.press(DeleteKeys.forwardDelete)
            #expect(engine.deleted == [1] && texts(host) == ["你好"])
        }
    }

    @Test func nothingWhenNotComposing() async {
        await inEnglish {
            let engine = FakeEngine()
            let host = host(engine)
            host.send(.delete(0))
            host.type("nihao")
            host.press(FakeHost.space)
            #expect(host.document == "你好" && host.preedit.isEmpty)
            host.send(.delete(0))
            #expect(!host.press(DeleteKeys.controlForwardDelete))
            #expect(engine.deleted.isEmpty && host.document == "你好", "\(engine.deleted)")
        }
    }

    @Test func clipboardHistorysRowsAreNone() async {
        await inEnglish {
            let engine = FakeEngine()
            let host = host(engine, history: ["gamma", "beta", "alpha"])
            host.press(FakeHost.at)
            host.type("i")
            host.press(FakeHost.tab)
            host.type("nihao")
            #expect(host.composer.engineState.isComposing && host.composer.draftCommand != nil)
            host.press(FakeHost.controlV)
            #expect(texts(host) == ["gamma", "beta", "alpha"], "clipboard history: \(texts(host))")
            for row in 0..<3 { host.send(.delete(row)) }
            #expect(engine.deleted.isEmpty, "\(engine.deleted)")
            #expect(texts(host) == ["gamma", "beta", "alpha"] && host.session.clipboardShown, "\(texts(host))")
        }
    }

    @Test func controlForwardDeleteOverClipboardHistoryDeletesNothing() async {
        await inEnglish {
            let engine = FakeEngine()
            let host = host(engine, history: ["gamma", "beta", "alpha"])
            host.press(FakeHost.at)
            host.type("i")
            host.press(FakeHost.tab)
            host.type("nihao")
            #expect(host.composer.engineState.isComposing && host.composer.draftCommand != nil)
            let (draft, highlighted) = (host.composer.draft, host.composer.engineState.highlighted)
            host.press(FakeHost.controlV)
            #expect(texts(host) == ["gamma", "beta", "alpha"] && host.session.clipboardShown, "clipboard history: \(texts(host))")
            #expect(host.press(DeleteKeys.controlForwardDelete), "taken: the app never has it")
            #expect(!host.session.clipboardShown && !texts(host).contains("gamma"), "the history hidden: \(texts(host))")
            #expect(engine.deleted.isEmpty, "no candidate deleted: \(engine.deleted)")
            #expect(host.composer.engineState.isComposing && engine.input == "nihao" && host.composer.draft == draft,
                    "still composing: \(engine.input) \(host.composer.draft)")
            #expect(host.document.isEmpty, "nothing put in: \(host.document)")
            #expect(host.composer.engineState.highlighted == highlighted)
            #expect(host.press(DeleteKeys.controlForwardDelete), "taken")
            #expect(engine.deleted == [highlighted], "the highlighted one: \(engine.deleted)")
            #expect(host.composer.engineState.isComposing && engine.input == "nihao" && host.document.isEmpty)
        }
    }
}

@Suite(.serialized, SuggestionsOneAtATime())
struct DeleteCandidateSuggestionsTests {
    @Test func suggestionsRowsAreNone() async throws {
        try await withInterfaceLanguage("en") {
            let world = SuggestionsWorld()
            try world.github()
            let engine = FakeEngine()
            let field = world.field(engine: engine)
            field.type("#7")
            let issues = ["#7001", "#7002", "#7090", "#7100", "#789"]
            #expect(field.waitForIssues(issues), "\(field.issuesShown)")
            for row in 0..<issues.count { field.host.send(.delete(row)) }
            #expect(engine.deleted.isEmpty && field.document == "#7", "\(engine.deleted) \(field.document)")
            #expect(field.issuesShown == issues, "the rows stay: \(field.issuesShown)")
            #expect(!field.press(DeleteKeys.controlForwardDelete), "the app's")
            #expect(engine.deleted.isEmpty)
        }
    }
}
