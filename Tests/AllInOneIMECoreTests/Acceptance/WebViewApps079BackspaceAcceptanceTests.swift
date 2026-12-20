import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct WebViewApps079BackspaceAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Base = TriggerPunctuationAcceptanceTests

    static let backspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")
    static let capsLockBackspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .capsLock)

    enum Shows: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case truthful
        case stale
        case lagging
        var testDescription: String { rawValue }
        static let behind: [Shows] = [.stale, .lagging]
    }

    static let reads: [Magic.Field] = [.readable, .macReads]

    final class Typist {
        let rig: Magic.Rig
        let shows: Shows
        private var unshown = 0

        init(_ field: Magic.Field, _ shows: Shows, trigger: String = "@", input: Language = .english) {
            rig = Magic.Rig(field, trigger: trigger, input: input)
            self.shows = shows
        }

        var host: FakeHost { rig.host }

        private func catchUp() {
            for _ in 0..<unshown where !host.document.isEmpty { host.document.removeLast() }
            unshown = 0
        }

        func type(_ text: String) {
            for character in text {
                catchUp()
                rig.type(String(character))
            }
        }

        func backspace(_ key: KeyEvent = WebViewApps079BackspaceAcceptanceTests.backspace) {
            if shows == .lagging { catchUp() }
            rig.press(key)
            unshown += 1
            if shows == .truthful { catchUp() }
        }

        func magicKey() { rig.magicKey() }
        var listOpen: Bool { rig.listOpen }
        var state: String { rig.state }
        func typedItsOwn(_ character: String) -> Bool { !rig.listOpen && rig.idle && host.document.hasSuffix(character) }
    }

    static func run(_ keys: [String], in typist: Typist) {
        for key in keys {
            if key == "⌫" { typist.backspace() } else { typist.type(key) }
        }
    }

    static func press(_ keys: [String], in rig: Magic.Rig) {
        for key in keys {
            if key == "⌫" { rig.press(backspace) } else { rig.type(key) }
        }
    }

    @Test(arguments: reads, Shows.behind)
    func behindTheBackspaceTheMemoryDecides(field: Magic.Field, shows: Shows) {
        for trigger in Magic.allTriggers {
            for (keys, opens) in [(["1", "⌫"], true), (["1", "2", "⌫", "⌫"], true), (["1", "2", "⌫"], false),
                                  (["1", "2", "3", "⌫"], false)] {
                let typist = Typist(field, shows, trigger: trigger)
                Self.run(keys, in: typist)
                typist.magicKey()
                let said = "\(field), \(shows): \(keys.joined(separator: " ")) \(trigger): \(typist.state)"
                if opens {
                    #expect(typist.listOpen, "\(said)")
                } else {
                    #expect(typist.typedItsOwn(trigger), "\(said)")
                }
            }
        }
    }

    @Test(arguments: reads, Shows.behind)
    func behindTheBackspaceInChineseInput(field: Magic.Field, shows: Shows) throws {
        let opens = Typist(field, shows, input: .chinese)
        try Magic.check(opens.rig, types: .chinese)
        Self.run(["1", "⌫"], in: opens)
        opens.magicKey()
        #expect(opens.listOpen, "\(field), \(shows): 1 ⌫ @: \(opens.state)")

        let after = Typist(field, shows, input: .chinese)
        Self.run(["1", "2", "⌫"], in: after)
        after.magicKey()
        #expect(after.typedItsOwn("@"), "\(field), \(shows): 1 2 ⌫ @: \(after.state)")
    }

    @Test(arguments: reads)
    func aTruthfulFieldDecides(field: Magic.Field) {
        for trigger in Magic.allTriggers {
            for keys in [["a", "b", "⌫"], ["a", "a", "⌫"]] {
                let typist = Typist(field, .truthful, trigger: trigger)
                Self.run(keys, in: typist)
                typist.magicKey()
                #expect(typist.host.document == "a" + trigger && typist.typedItsOwn(trigger),
                        "\(field): \(keys.joined(separator: " ")) \(trigger): \(typist.state)")
            }
            for keys in [["1", "⌫"], ["a", "⌫"], ["a", "b", "⌫", "⌫"]] {
                let typist = Typist(field, .truthful, trigger: trigger)
                Self.run(keys, in: typist)
                typist.magicKey()
                #expect(typist.listOpen && typist.host.document.isEmpty,
                        "\(field): \(keys.joined(separator: " ")) \(trigger): \(typist.state)")
            }
        }
    }

    @Test(arguments: reads)
    func anyOtherCharacterTheFieldTellsDecides(field: Magic.Field) {
        for (shown, opens) in [("x", false), ("1", false), ("hello x", false), ("hello\n", true), ("", true)] {
            let typist = Typist(field, .stale)
            Self.run(["1", "2", "⌫"], in: typist)
            typist.host.document = shown
            typist.magicKey()
            let said = "\(field): 1 2 ⌫, the field tells \(String(reflecting: shown)), then @: \(typist.state)"
            if opens {
                #expect(typist.listOpen, "\(said)")
            } else {
                #expect(typist.typedItsOwn("@"), "\(said)")
            }
        }
    }

    @Test(arguments: reads)
    func onlyWhatTheBackspacesSinceTheLastCharacterTookOutIsDoubted(field: Magic.Field) {
        let retyped = Typist(field, .truthful)
        Self.run(["2", "⌫", "2"], in: retyped)
        retyped.magicKey()
        #expect(retyped.host.document == "2@" && retyped.typedItsOwn("@"), "\(field): 2 ⌫ 2 @: \(retyped.state)")

        let stale = Typist(field, .stale)
        Self.run(["1", "2", "⌫", "3", "⌫"], in: stale)
        stale.magicKey()
        #expect(stale.typedItsOwn("@"), "\(field): 1 2 ⌫ 3 ⌫ @: \(stale.state)")

        let none = Typist(field, .stale)
        Self.run(["1", "⌫", "2", "⌫"], in: none)
        none.magicKey()
        #expect(none.listOpen, "\(field): 1 ⌫ 2 ⌫ @ (nothing typed left): \(none.state)")
    }

    @Test(arguments: reads, Shows.behind)
    func afterAClickInTheFieldTheFieldDecides(field: Magic.Field, shows: Shows) {
        let noClick = Typist(field, shows)
        Self.run(["1", "⌫"], in: noClick)
        noClick.magicKey()
        #expect(noClick.listOpen, "\(field), \(shows): 1 ⌫ @, no click: \(noClick.state)")

        let clicked = Typist(field, shows)
        Self.run(["1", "⌫"], in: clicked)
        clicked.rig.clickInTheField()
        #expect(clicked.host.document == "1", "the premise: the field still tells 1")
        clicked.magicKey()
        #expect(clicked.typedItsOwn("@") && clicked.host.document == "1@",
                "\(field), \(shows): 1 ⌫, a click, @: \(clicked.state)")
    }

    @Test(arguments: reads, Shows.behind)
    func afterAButtonToldByTheSystemTheFieldDecides(field: Magic.Field, shows: Shows) {
        let clicked = Typist(field, shows)
        Self.run(["1", "⌫"], in: clicked)
        clicked.rig.world.button()
        clicked.magicKey()
        #expect(clicked.typedItsOwn("@") && clicked.host.document == "1@",
                "\(field), \(shows): 1 ⌫, a button used (told by the system), @: \(clicked.state)")

        let twoTyped = Typist(field, shows)
        Self.run(["1", "2", "⌫"], in: twoTyped)
        twoTyped.rig.world.button()
        twoTyped.magicKey()
        #expect(twoTyped.typedItsOwn("@"), "\(field), \(shows): 1 2 ⌫, a button used, @: \(twoTyped.state)")
    }

    @Test(arguments: Magic.Field.silent)
    func whereTheFieldTellsNothingBackspaceGoesBackThroughWhatWasTyped(field: Magic.Field) {
        for trigger in Magic.allTriggers {
            for keys in [["a", "b", "⌫"], ["h", "e", "l", "l", "o", "⌫", "⌫"], ["a", " ", "⌫"]] {
                let rig = Magic.Rig(field, trigger: trigger, input: .english)
                Self.press(keys, in: rig)
                rig.magicKey()
                #expect(!rig.listOpen && rig.idle && rig.document.hasSuffix(trigger),
                        "\(field): \(keys.joined(separator: " ")) \(trigger): \(rig.state)")
            }
            for keys in [["a", "⌫"], ["a", "b", "⌫", "⌫"], ["a", "⌫", "⌫"], ["⌫"]] {
                let rig = Magic.Rig(field, trigger: trigger, input: .english)
                Self.press(keys, in: rig)
                rig.magicKey()
                #expect(rig.listOpen, "\(field): \(keys.joined(separator: " ")) \(trigger): \(rig.state)")
            }
        }
    }

    @Test(arguments: Magic.Field.silent)
    func theOneTypedBeforeIsTheLastWhateverItIs(field: Magic.Field) {
        let rig = Magic.Rig(field, trigger: "@", input: .english)
        rig.type("a b")
        rig.press(Self.backspace)
        rig.magicKey()
        #expect(rig.listOpen, "\(field): a ␣ b ⌫ @: \(rig.state)")

        let word = Magic.Rig(field, trigger: "@", input: .english)
        word.type("a bc")
        word.press(Self.backspace)
        word.magicKey()
        #expect(!word.listOpen && word.idle && word.document.hasSuffix("@"), "\(field): a ␣ b c ⌫ @: \(word.state)")
    }

    @Test(arguments: Magic.Field.silent)
    func capsLockIsNoModifierForBackspace(field: Magic.Field) {
        let rig = Magic.Rig(field, trigger: "@", input: .english)
        rig.type("ab")
        rig.press(Self.capsLockBackspace)
        rig.magicKey()
        #expect(!rig.listOpen && rig.idle && rig.document.hasSuffix("@"), "\(field): a b ⇪⌫ @: \(rig.state)")

        let none = Magic.Rig(field, trigger: "@", input: .english)
        none.type("a")
        none.press(Self.capsLockBackspace)
        none.magicKey()
        #expect(none.listOpen, "\(field): a ⇪⌫ @: \(none.state)")
    }

    @Test(arguments: Magic.Field.silent)
    func theNewest64AreKept(field: Magic.Field) {
        let kept = Magic.Rig(field, trigger: "@", input: .english)
        kept.type(String(repeating: "a", count: 64))
        for _ in 0..<63 { kept.press(Self.backspace) }
        kept.magicKey()
        #expect(!kept.listOpen && kept.idle && kept.document.hasSuffix("@"), "\(field): 64 typed, 63 ⌫: \(kept.state)")

        let gone = Magic.Rig(field, trigger: "@", input: .english)
        gone.type(String(repeating: "a", count: 65))
        for _ in 0..<64 { gone.press(Self.backspace) }
        gone.magicKey()
        #expect(gone.listOpen, "\(field): 65 typed, 64 ⌫: \(gone.state)")
    }

    @Test(arguments: Magic.Field.silent)
    func aClickSinceMakesTheMemoryUnknown(field: Magic.Field) {
        let rig = Magic.Rig(field, trigger: "@", input: .english)
        rig.type("ab")
        rig.press(Self.backspace)
        rig.clickInTheField()
        rig.magicKey()
        #expect(rig.listOpen, "\(field): a b ⌫, a click, @: \(rig.state)")
    }

    static let forgetting: [(name: String, key: KeyEvent)] = [
        ("⌥⌫", KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .option)),
        ("⌘⌫", KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .command)),
        ("⇧⌫", KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .shift)),
        ("⌃⌫", KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .control)),
        ("⌦", KeyEvent(keyCode: VirtualKey.forwardDelete, characters: "\u{F728}")),
        ("←", KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")),
        ("→", KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}")),
        ("⏎", FakeHost.enter),
        ("⌃A", KeyEvent(keyCode: 0x00, characters: "\u{01}", charactersIgnoringModifiers: "a", modifiers: .control)),
    ]

    @Test(arguments: Magic.Field.silent)
    func afterOtherKeysNothingIsKnown(field: Magic.Field) {
        for (name, key) in Self.forgetting {
            for backspaceFirst in [false, true] {
                let rig = Magic.Rig(field, trigger: "@", input: .english)
                rig.type("ab")
                if backspaceFirst { rig.press(Self.backspace) }
                rig.press(key)
                rig.magicKey()
                #expect(rig.listOpen, "\(field): a b\(backspaceFirst ? " ⌫" : "") \(name) @: \(rig.state)")
            }
        }
    }

    @Test(arguments: Magic.Field.silent)
    func aBackspaceOnPinyinLeavesTheMemory(field: Magic.Field) throws {
        let rig = Magic.Rig(field, trigger: "@")
        try Magic.check(rig, types: .chinese)
        rig.type("3ni")
        rig.press(Self.backspace)
        rig.press(Self.backspace)
        try #require(!rig.host.composer.isComposing && rig.document == "3", "\(field): \(rig.state)")
        rig.magicKey()
        #expect(!rig.listOpen && rig.idle && rig.document == "3@", "\(field): 3 ni ⌫ ⌫ @: \(rig.state)")

        let after = Magic.Rig(field, trigger: "@")
        after.type("12ni")
        after.press(Self.backspace)
        after.press(Self.backspace)
        after.press(Self.backspace)
        after.magicKey()
        #expect(!after.listOpen && after.idle && after.document.hasSuffix("@"), "\(field): 1 2 ni ⌫ ⌫ ⌫ @: \(after.state)")

        let none = Magic.Rig(field, trigger: "@")
        none.type("1ni")
        for _ in 0..<3 { none.press(Self.backspace) }
        none.magicKey()
        #expect(none.listOpen, "\(field): 1 ni ⌫ ⌫ ⌫ @: \(none.state)")
    }

    @Test(arguments: Magic.Field.silent)
    func digitPunctuationFollowsTheMemory(field: Magic.Field) throws {
        for (keys, mark) in [(["1", "2", "⌫"], "."), (["1", "a", "⌫"], "."), (["1", "2", "⌫", "⌫"], "。"), (["1", "⌫"], "。")] {
            let rig = Magic.Rig(field, trigger: "@")
            try Magic.check(rig, types: .chinese)
            Self.press(keys, in: rig)
            try #require(!rig.host.composer.isComposing, "\(field): \(rig.state)")
            let before = rig.document
            rig.type(".")
            #expect(rig.document == before + mark, "\(field): \(keys.joined(separator: " ")) .: \(rig.state)")
        }
    }

    static func typed(_ text: String, into memory: inout LastTyped) {
        for character in text { memory.answered(k(String(character)), passedOn: true, inserted: nil, at: 1) }
    }

    @Test func backspaceGoesBackThroughWhatWasTyped() {
        var memory = LastTyped()
        Self.typed("ab", into: &memory)
        memory.answered(Self.backspace, passedOn: true, inserted: nil, at: 2)
        #expect(memory.character == "a" && memory.deleted == ["b"], "\(memory)")
        memory.answered(Self.backspace, passedOn: true, inserted: nil, at: 3)
        #expect(memory.character == nil && memory.deleted == ["b", "a"], "\(memory)")
        memory.answered(Self.backspace, passedOn: true, inserted: nil, at: 4)
        #expect(memory.character == nil && memory.deleted.isEmpty && memory.fieldCharacter == nil, "\(memory)")
    }

    @Test func aCharacterTypedEndsWhatIsDoubted() {
        var memory = LastTyped()
        Self.typed("12", into: &memory)
        memory.answered(Self.backspace, passedOn: true, inserted: nil, at: 2)
        Self.typed("3", into: &memory)
        #expect(memory.character == "3" && memory.deleted.isEmpty, "\(memory)")

        var same = LastTyped()
        Self.typed("aa", into: &same)
        same.answered(Self.backspace, passedOn: true, inserted: nil, at: 2)
        #expect(same.character == "a" && same.deleted == ["a"], "\(same)")
    }

    @Test func onlyBackspaceAloneGoesBack() {
        #expect(LastTyped.deletesBackward(Self.backspace))
        #expect(LastTyped.deletesBackward(Self.capsLockBackspace))
        for (name, key) in Self.forgetting {
            #expect(!LastTyped.deletesBackward(key), "\(name)")
            var memory = LastTyped()
            Self.typed("ab", into: &memory)
            memory.answered(key, passedOn: true, inserted: nil, at: 2)
            #expect(memory.character == nil && memory.deleted.isEmpty && memory.fieldCharacter == nil, "\(name): \(memory)")
        }
        var caps = LastTyped()
        Self.typed("ab", into: &caps)
        caps.answered(Self.capsLockBackspace, passedOn: true, inserted: nil, at: 2)
        #expect(caps.character == "a", "\(caps)")
    }

    @Test func aBackspaceTakenLeavesTheMemory() {
        var memory = LastTyped()
        Self.typed("123", into: &memory)
        memory.answered(Self.backspace, passedOn: true, inserted: nil, at: 2)
        let before = memory
        memory.answered(Self.backspace, passedOn: false, inserted: nil, at: 3)
        #expect(memory == before, "\(memory) was \(before)")
        #expect(memory.character == "2" && memory.deleted == ["3"] && memory.time == 2)
    }

    @Test func theMemoryKeepsTheNewest64() {
        let letters = (0..<70).map { Character(Unicode.Scalar(UInt8(0x61 + $0 % 26))) }
        var kept = LastTyped()
        Self.typed(String(letters.prefix(64)), into: &kept)
        for _ in 0..<63 { kept.answered(Self.backspace, passedOn: true, inserted: nil, at: 2) }
        #expect(kept.character == letters[0] && kept.deleted.count == 63, "\(kept)")

        var gone = LastTyped()
        Self.typed(String(letters.prefix(65)), into: &gone)
        for _ in 0..<64 { gone.answered(Self.backspace, passedOn: true, inserted: nil, at: 2) }
        #expect(gone.character == nil && gone.deleted.count == 64, "\(gone)")
        #expect(gone.deleted.first == letters[64] && gone.deleted.last == letters[1], "\(gone.deleted)")
        #expect(LastTyped.runLimit == 64)
    }

    @Test func theLastDigitFollowsBackspace() {
        for (text, digit) in [("12", Character("1")), ("1a", "1"), ("a1", nil), ("1", nil)] as [(String, Character?)] {
            var memory = LastTyped()
            Self.typed(text, into: &memory)
            memory.answered(Self.backspace, passedOn: true, inserted: nil, at: 2)
            #expect(memory.fieldCharacter == digit, "\(text) ⌫: \(String(describing: memory.fieldCharacter))")
        }
    }

    @Test func forgettingForgetsWhatIsDoubted() {
        var memory = LastTyped()
        Self.typed("12", into: &memory)
        memory.answered(Self.backspace, passedOn: true, inserted: nil, at: 2)
        memory.forget()
        #expect(memory.character == nil && memory.deleted.isEmpty && memory.fieldCharacter == nil, "\(memory)")
        memory.answered(Self.backspace, passedOn: true, inserted: nil, at: 3)
        #expect(memory.character == nil && memory.deleted.isEmpty, "a ⌫ after forgetting goes back through nothing: \(memory)")
    }
}
