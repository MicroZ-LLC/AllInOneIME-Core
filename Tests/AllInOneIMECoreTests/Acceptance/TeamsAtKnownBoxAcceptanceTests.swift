import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct TeamsAtKnownBoxAcceptanceTests {
    typealias Rig = TeamsAtDeletedTextRig
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace

    static let panelKeys: [[String]] = [["⎋"], ["↓", "↑", "↓", "⎋"], ["tr", "⌫", "⌫", "⎋"], ["tr", "↓", "⌫", "⌫", "↓", "⎋"]]

    static func onlyAccessibilityKnows(_ field: Magic.Field, _ key: Rig.MagicKey, trigger: String = "@", input: Language = .english) throws -> Rig {
        let rig = try Rig(field, key, trigger: trigger, input: input, there: "c")
        rig.accessibility.answer = 0
        TeamsAt.takeFocus(rig.typist)
        return rig
    }

    static func play(_ steps: [String], _ rig: Rig) {
        for step in steps {
            switch step {
            case "⎋": rig.press(FakeHost.escape)
            case "↓": rig.press(FakeHost.down)
            case "↑": rig.press(FakeHost.up)
            case "⌫": rig.press(Backspace.backspace)
            default: rig.type(step)
            }
        }
    }

    static func playWhileTheAppTellsC(_ steps: [String], _ rig: Rig) {
        play(steps, rig)
        rig.host.document = "c"
    }

    @Test(arguments: Magic.allTriggers)
    func theOrderThatFailedOnTheScreenOpensTheListEachTime(trigger: String) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                let rig = try Rig(field, .character, trigger: trigger)
                rig.accessibility.answer = 0
                func opensTheList(_ note: String) {
                    rig.typist.magicKey()
                    #expect(rig.typist.listOpen, "\(field), \(trigger), \(note): \(rig.typist.state)")
                }
                func abcAndThreeBackspaces() {
                    Self.playWhileTheAppTellsC(["abc", "⌫", "⌫", "⌫"], rig)
                }
                abcAndThreeBackspaces()
                opensTheList("first")
                Self.playWhileTheAppTellsC(["⎋"], rig)
                rig.composer.setInputMode(.chinese)
                rig.type("abc")
                try #require(rig.composer.engineState.isComposing, "\(field): \(rig.typist.state)")
                Self.playWhileTheAppTellsC(["⎋"], rig)
                rig.press(Rig.commandA)
                Self.playWhileTheAppTellsC(["⌫"], rig)
                opensTheList("after ⌘A ⌫")
                Self.playWhileTheAppTellsC(["⎋"], rig)
                rig.composer.setInputMode(.english)
                abcAndThreeBackspaces()
                opensTheList("the last time")
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, panelKeys)
    func keysThatOnlyThePanelTakesKeepWhatIsKnown(_ key: Rig.MagicKey, _ steps: [String]) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                let rig = try Self.onlyAccessibilityKnows(field, key), asked = rig.accessibility.count
                rig.pressMagicKey()
                try #require(rig.typist.listOpen, "\(field): \(rig.typist.state)")
                Self.play(steps, rig)
                try #require(rig.typist.rig.idle && rig.host.document == "c" && rig.accessibility.count == asked, "\(field): \(rig.typist.state)")
                #expect(rig.host.session.caretOffsetNow() == 0, "\(field), \(steps)")
                rig.pressMagicKey()
                #expect(rig.typist.listOpen && rig.host.document == "c", "\(field), \(steps): \(rig.typist.state)")
            }
        }
    }

    @Test(arguments: Magic.allTriggers)
    func aRequestThatEscapePutsInEndsWhatIsKnown(trigger: String) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                let rig = try Self.onlyAccessibilityKnows(field, .character, trigger: trigger)
                rig.typist.magicKey()
                Self.play(["tr", "⎋"], rig)
                try #require(rig.host.document == "c" + trigger + "tr" && rig.typist.rig.idle, "\(field): \(rig.typist.state)")
                rig.typist.magicKey()
                #expect(TeamsAt.typedItsOwn(rig.typist, trigger, .english), "\(field), \(trigger): \(rig.typist.state)")
            }
        }
    }

    @Test(arguments: [("x", Language.english), ("xy", .english), ("nihao ", .chinese)])
    func aKeyThatChangesTheFieldEndsWhatIsKnown(_ typed: String, _ input: Language) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                for trigger in Magic.allTriggers {
                    let rig = try Self.onlyAccessibilityKnows(field, .character, trigger: trigger, input: input)
                    rig.type(typed)
                    let there = rig.host.document
                    try #require(there != "c", "\(field): \(rig.typist.state)")
                    rig.typist.magicKey()
                    #expect(TeamsAt.typedItsOwn(rig.typist, trigger, input) && rig.host.document.hasPrefix(there), "\(field), \(trigger): \(rig.typist.state)")
                }
            }
        }
    }

    @Test(arguments: [("x", "x", Language.english), ("xy", "xy", .english), ("nihao ", "你好", .chinese)])
    func aReplyGetsWhatWasTypedIntoTheEmptyBox(_ typed: String, _ there: String, _ input: Language) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                let rig = try Self.onlyAccessibilityKnows(field, .combination, input: input)
                rig.type(typed)
                try #require(rig.host.document == "c" + there, "\(field): \(rig.typist.state)")
                rig.host.document = there
                rig.composer.setInputMode(.english)
                rig.pressMagicKey()
                let sent = rig.ask("reply say yes")
                #expect(sent.contains { $0.contains("<field_before_caret>\n" + there) }, "\(field): \(sent), \(rig.typist.state)")
            }
        }
    }
}
