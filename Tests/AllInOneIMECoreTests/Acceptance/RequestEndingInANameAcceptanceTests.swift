import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct RequestEndingInANameAcceptanceTests {
    typealias Rig = TwoCommandsRig

    struct Seen: Equatable {
        let draft: String?
        let document: String
        let selection: Range<Int>?
        let phase: Composer.Phase
        let rows: [String]?
        let highlighted: Int?
        let footer: String?
        let requests: Int

        init(_ rig: Rig) {
            func plain(_ text: String) -> String { text.replacingOccurrences(of: rig.pair.trigger, with: "") }
            draft = plain(rig.composer.draft)
            document = plain(rig.host.document)
            (selection, phase, requests) = (rig.host.selection, rig.composer.phase, rig.rig.requests)
            (rows, highlighted) = (rig.host.panel?.rows.map(\.text), rig.host.panel?.highlighted)
            footer = rig.host.panel?.footer
        }
    }

    enum Key: CaseIterable, Sendable {
        case escape, up, down, left, tab

        func press(in rig: Rig) {
            switch self {
            case .escape: rig.host.press(FakeHost.escape)
            case .up: rig.host.press(FakeHost.up)
            case .down: rig.host.press(FakeHost.down)
            case .left:
                rig.host.press(SelectionReadRig.left)
                rig.type("x")
            case .tab: rig.host.press(FakeHost.tab)
            }
        }
    }

    static func people(_ pair: TwoCommands) -> [String] { ["jack", "sid", String(pair.second.prefix(1)) + "ohn"] }

    static func send(_ rig: Rig, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> RASent {
        let document = rig.host.document
        rig.rig.answers(Rig.versions)
        rig.host.press(FakeHost.enter)
        try #require(rig.composer.isLevelTwo, "\(note): Return sent nothing: \(rig.composer.draft), \(rig.host.document)", sourceLocation: sourceLocation)
        try rig.rig.finish()
        #expect(rig.rig.requests == 1, "\(note): \(rig.rig.requests) requests", sourceLocation: sourceLocation)
        #expect(rig.host.document == document, "\(note): \(rig.host.document)", sourceLocation: sourceLocation)
        return try rig.sent()
    }

    @Test(arguments: TwoCommands.some)
    func returnSendsARequestThatEndsInAPersonsName(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for person in Self.people(pair) {
                let rig = Rig(pair), words = "thanks \(pair.trigger)\(person)"
                rig.open(pair.opening + words)
                rig.expectOnlyTheFirst(try Self.send(rig, words), about: words)
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func returnSendsARequestThatEndsInAPersonsNameWithTheSelectedText(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for person in Self.people(pair) {
                let rig = Rig(pair, selecting: true), words = "thank \(pair.trigger)\(person)"
                rig.open(pair.opening + words)
                let asked = try Self.send(rig, words).lastUser
                #expect(Rig.times(words, in: asked) == 1 && Rig.times(Rig.selected, in: asked) == 1, "\(words): \(asked)")
            }
        }
    }

    @Test(arguments: TwoCommands.some, [false, true])
    func returnSendsAQuestionThatEndsInAPersonsName(_ pair: TwoCommands, _ selecting: Bool) async throws {
        try await withInterfaceLanguage("en") {
            for person in selecting ? ["jack"] : ["jack", "sid"] {
                let rig = Rig(pair, selecting: selecting), words = "who is \(pair.trigger)\(person)"
                rig.open(pair.trigger + "question " + words)
                let asked = try Self.send(rig, words).lastUser
                #expect(Rig.times(words, in: asked) == 1 && asked.contains(Rig.selected) == selecting, "\(words): \(asked)")
                #expect(rig.composer.isQuestionChat, "\(words)")
            }
        }
    }

    @Test(arguments: TwoCommands.some, [false, true])
    func behindAPersonsNameThePanelIsTheOneOfTheDraft(_ pair: TwoCommands, _ selecting: Bool) async {
        await withInterfaceLanguage("en") {
            for person in Self.people(pair) {
                let (named, plain) = (Rig(pair, selecting: selecting), Rig(pair, selecting: selecting))
                named.open(pair.opening + "thanks " + pair.trigger + person)
                plain.open(pair.opening + "thanks " + person)
                #expect(named.listed.isEmpty, "\(person): \(named.listed)")
                #expect(Seen(named) == Seen(plain), "\(person)")
                #expect(named.host.panel?.footer.isEmpty == false, "the premise: a draft has a footer")
            }
        }
    }

    @Test(arguments: TwoCommands.some, Key.allCases)
    func behindAPersonsNameAKeyDoesWhatItDoesInADraft(_ pair: TwoCommands, _ key: Key) async {
        await withInterfaceLanguage("en") {
            for selecting in [false, true] {
                for person in Self.people(pair).suffix(selecting ? 1 : 2) {
                    let (named, plain) = (Rig(pair, selecting: selecting), Rig(pair, selecting: selecting))
                    named.open(pair.opening + "thanks " + pair.trigger + person)
                    plain.open(pair.opening + "thanks " + person)
                    key.press(in: named)
                    key.press(in: plain)
                    #expect(Seen(named) == Seen(plain), "\(person), selecting \(selecting)")
                }
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func aNameOfACommandIsStillCompleted(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair)
            rig.open(pair.opening + Rig.text + " " + pair.trigger + pair.second.prefix(2))
            #expect(rig.listed.contains(pair.second), "\(rig.listed)")
            rig.host.press(FakeHost.enter)
            #expect(rig.composer.draft == pair.opening + Rig.text + " " + pair.alsoSecond + " " && rig.rig.requests == 0, "\(rig.state)")
            rig.expectBoth(try Self.send(rig, pair.written), about: Rig.text)
        }
    }

    @Test(arguments: TwoCommands.some)
    func inChineseALetterThatBeginsNoCommandGoesToThePinyin(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(pair)
            rig.host.composer.setInputMode(.chinese)
            rig.open(pair.opening + pair.trigger + "wo")
            #expect(rig.composer.engineState.isComposing && rig.composer.draft == pair.opening + pair.trigger, "\(rig.composer.draft)")
            rig.host.press(FakeHost.space)
            #expect(rig.composer.draft == pair.opening + pair.trigger + "我", "\(rig.composer.draft)")
            let named = Rig(pair)
            named.host.composer.setInputMode(.chinese)
            named.open(pair.opening + pair.trigger + pair.second.prefix(1))
            #expect(!named.composer.engineState.isComposing && named.listed.contains(pair.second), "\(named.listed)")
        }
    }

    @Test(arguments: [PresetCommand.translate, .improve])
    func inChineseALetterFromTheMiddleOfACommandsNameGoesToThePinyin(_ first: PresetCommand) async throws {
        try await withInterfaceLanguage("en") {
            let pair = TwoCommands(trigger: "@", leads: first, names: .standard), rig = Rig(pair)
            let (letters, person) = first == .translate ? ("mali", "马丽") : ("lilei", "李雷")
            let engine = try #require(rig.composer.primaryEngine as? FakeEngine)
            engine.dictionary.merge(["xiexie": ["谢谢"], "ali": ["阿里"], letters: [person]]) { $1 }
            rig.host.composer.setInputMode(.chinese)
            rig.open(pair.opening + "xiexie ")
            let words = pair.opening + "谢谢"
            try #require(rig.composer.draft == words, "the premise: \(rig.composer.draft)")
            try #require(!pair.second.hasPrefix(letters.prefix(1)) && pair.second.contains(letters.prefix(1)), "the premise: \(pair.second)")
            rig.type(pair.trigger + letters)
            rig.host.press(FakeHost.space)
            #expect(rig.composer.draft == words + pair.trigger + person, "\(rig.composer.draft)")
        }
    }

    static let keyCodes: [Character: UInt16] = ["j": 0x26, "a": 0x00, "c": 0x08, "k": 0x28, "g": 0x05, "s": 0x01]

    static func typeOnKoreanKeys(_ letters: String, in rig: Rig) {
        for letter in letters { rig.host.press(KeyEvent(keyCode: keyCodes[letter] ?? 0, characters: String(letter))) }
    }

    @Test(arguments: TwoCommands.some)
    func inKoreanAPersonsNameStaysLatin(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(pair) { $0.setOrder([Language.english, .korean]) }
            rig.host.session.services.hangulTables = { PackData.hangul }
            rig.host.focus()
            rig.host.composer.setInputMode(.korean)
            rig.open(pair.opening)
            #expect(rig.composer.inputLanguage == .korean, "the premise: Korean input")
            Self.typeOnKoreanKeys("gks", in: rig)
            rig.host.press(FakeHost.space)
            #expect(rig.composer.draft == pair.opening + "한 ", "the premise: \(rig.composer.draft)")
            rig.type(pair.trigger)
            Self.typeOnKoreanKeys("jack", in: rig)
            #expect(rig.composer.draft == pair.opening + "한 " + pair.trigger + "jack" && rig.composer.hangul.isEmpty, "\(rig.composer.draft)")
        }
    }
}
