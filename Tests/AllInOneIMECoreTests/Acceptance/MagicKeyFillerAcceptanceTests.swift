import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct MagicKeyFillerAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests

    static let fillers = ["\u{FEFF}", "\u{200B}", "\u{2060}"]
    static let notFillers = ["o", " ", "1", "中", "\u{200D}", "\u{200C}"]
    static let triggers = ["@", "~"]

    static func scalars(_ text: String) -> String {
        text.unicodeScalars.map { String($0.value, radix: 16, uppercase: true) }.joined(separator: " ")
    }

    @Test(arguments: fillers)
    func aZeroWidthFillerBeforeTheCaretOpensTheList(filler: String) throws {
        let character = try #require(filler.first)
        #expect(Composer.opensList(after: character), "U+\(Self.scalars(filler)) before the caret does not open the list")
    }

    @Test(arguments: notFillers)
    func visibleTextAndJoinersBeforeTheCaretDoNotOpenTheList(text: String) throws {
        let character = try #require(text.first)
        #expect(!Composer.opensList(after: character), "U+\(Self.scalars(text)) before the caret opens the list")
    }

    @Test func nothingKnownOrALineBreakBeforeTheCaretOpensTheList() {
        #expect(Composer.opensList(after: nil))
        #expect(Composer.opensList(after: "\n"))
    }

    @Test(arguments: fillers, triggers)
    func theMagicKeyAfterAFillerOpensTheList(filler: String, trigger: String) {
        for field in Magic.Field.telling {
            for input in Magic.inputs {
                let rig = Magic.Rig(field, trigger: trigger, input: input, document: filler)
                rig.magicKey()
                #expect(rig.listOpen && rig.document == filler,
                        "\(field), \(input): U+\(Self.scalars(filler)) before the caret, then \(trigger): \(rig.state)")
            }
        }
    }

    @Test(arguments: fillers, triggers)
    func aFillerRightBeforeTheCaretCountsAsNothingWhateverIsBeforeIt(filler: String, trigger: String) {
        for field in Magic.Field.telling {
            let document = "hello" + filler
            let rig = Magic.Rig(field, trigger: trigger, input: .english, document: document)
            rig.magicKey()
            #expect(rig.listOpen && rig.document == document,
                    "\(field): hello then U+\(Self.scalars(filler)) before the caret, then \(trigger): \(rig.state)")
        }
    }

    @Test(arguments: ["o", "中", "\u{200D}", "\u{200C}", " "], triggers)
    func anythingElseBeforeTheCaretKeepsTheKeyAsItself(before: String, trigger: String) {
        for field in Magic.Field.telling {
            let rig = Magic.Rig(field, trigger: trigger, input: .english, document: before)
            rig.magicKey()
            #expect(!rig.listOpen && rig.document == before + trigger,
                    "\(field): U+\(Self.scalars(before)) before the caret, then \(trigger): \(rig.state)")
        }
    }

    @Test(arguments: triggers, Backspace.reads)
    func typedAndBackspacedBackToTheFillerTheListOpens(trigger: String, field: Magic.Field) throws {
        let typist = Backspace.Typist(field, .truthful, trigger: trigger)
        typist.host.document = "\u{FEFF}"
        typist.type("abc")
        try #require(typist.host.document == "\u{FEFF}abc", "the premise: \(typist.state)")
        for _ in 0..<3 { typist.backspace() }
        try #require(typist.host.document == "\u{FEFF}", "the premise: \(typist.state)")
        typist.magicKey()
        #expect(typist.listOpen && typist.host.document == "\u{FEFF}",
                "\(field): filler, abc, three backspaces, then \(trigger): \(typist.state)")
    }

    @Test(arguments: triggers, Backspace.reads)
    func typedAndBackspacedBackToRealTextTheKeyIsItself(trigger: String, field: Magic.Field) throws {
        let typist = Backspace.Typist(field, .truthful, trigger: trigger)
        typist.host.document = "o"
        typist.type("abc")
        for _ in 0..<3 { typist.backspace() }
        try #require(typist.host.document == "o", "the premise: \(typist.state)")
        typist.magicKey()
        #expect(typist.typedItsOwn(trigger) && typist.host.document == "o" + trigger,
                "\(field): o, abc, three backspaces, then \(trigger): \(typist.state)")
    }
}
