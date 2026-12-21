import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct MagicKeyLineStartOnlyAcceptanceTests {
    typealias Start = MagicKeyAtStartAcceptanceTests
    typealias Rig = Start.Rig
    typealias Field = Start.Field

    static let opening: [Character?] = [nil, "\n", "\r", "\r\n", "\u{2028}", "\u{2029}", "\u{200B}", "\u{FEFF}", "\u{2060}"]
    static let typedAsIs: [Character] = [" ", "\t", "\u{3000}", "\u{2003}", "\u{00A0}", "\u{202F}", "\u{2007}", "a", "Z", "3", ".", "_", "-",
                                         "!", "@", "好", "，", "…", "¥", "😀"]

    @Test func theRuleIsLineStartOrAFillerOnly() {
        for before in Self.opening {
            #expect(Composer.opensList(after: before), "after \(String(reflecting: before)) the key opens the list")
        }
        for before in Self.typedAsIs {
            #expect(!Composer.opensList(after: before), "after \(String(reflecting: before)) the key is typed as it is")
        }
    }

    @Test(arguments: Field.telling, Start.allTriggers)
    func afterASpaceATabOrAFullWidthSpaceTheKeyIsTypedAsIs(field: Field, trigger: String) throws {
        for input in Start.inputs {
            for document in ["hi ", "hi\t", "你好\u{3000}", "你好 ", "cd ~", "hi\u{2003}"] {
                let rig = Rig(field, trigger: trigger, input: input, document: document)
                try Start.check(rig, types: input)
                rig.magicKey()
                let typed = Start.character(trigger, in: input)
                #expect(rig.document == document + typed && rig.idle,
                        "\(field), \(input): \(String(reflecting: document)) then \(trigger): \(rig.state)")
            }
        }
    }

    @Test(arguments: Field.telling, Start.allTriggers)
    func aLineBreakOrAFillerStillOpensTheList(field: Field, trigger: String) throws {
        for input in Start.inputs {
            for document in ["hi\n", "hi\u{2028}", "hi\u{200B}", "hi\u{FEFF}", "hi\u{2060}"] {
                let rig = Rig(field, trigger: trigger, input: input, document: document)
                try Start.check(rig, types: input)
                rig.magicKey()
                #expect(rig.listOpen && rig.document == document,
                        "\(field), \(input): \(String(reflecting: document)) then \(trigger): \(rig.state)")
            }
        }
    }

    @Test(arguments: Field.silent, Start.allTriggers)
    func typedSpaceThenTheKeyIsTypedAsIsInSilentFields(field: Field, trigger: String) throws {
        let english = Rig(field, trigger: trigger, input: .english)
        try Start.check(english, types: .english)
        english.type("hi ")
        try #require(english.document == "hi ", "\(field): \(english.state)")
        english.magicKey()
        #expect(english.document == "hi " + trigger && english.idle, "\(field), English: hi \(trigger): \(english.state)")

        let chinese = Rig(field, trigger: trigger)
        try Start.check(chinese, types: .chinese)
        chinese.pinyin("nihao")
        chinese.type(" ")
        try #require(chinese.document == "你好 ", "\(field): \(chinese.state)")
        chinese.magicKey()
        let typed = Start.character(trigger, in: .chinese)
        #expect(chinese.document == "你好 " + typed && chinese.idle, "\(field), Chinese: 你好 \(trigger): \(chinese.state)")
    }

    @Test(arguments: Field.allCases)
    func cdTildeThenTheTildeIsTypedAndNeverOpensTheCommands(field: Field) throws {
        let rig = Rig(field, trigger: "~", input: .english)
        try Start.check(rig, types: .english)
        rig.type("cd ~")
        try #require(rig.document == "cd ~", "\(field): \(rig.state)")
        rig.magicKey()
        #expect(rig.document == "cd ~~" && rig.idle && !rig.listOpen, "\(field): cd ~~: \(rig.state)")
    }

    @Test(arguments: Field.allCases)
    func hiSpaceAtInAChatFieldIsTypedAsIs(field: Field) throws {
        let english = Rig(field, trigger: "@", input: .english)
        try Start.check(english, types: .english)
        english.type("hi ")
        try #require(english.document == "hi ", "\(field): \(english.state)")
        english.magicKey()
        #expect(english.document == "hi @" && english.idle && !english.listOpen, "\(field), English: hi @: \(english.state)")

        let chinese = Rig(field, trigger: "@")
        try Start.check(chinese, types: .chinese)
        chinese.pinyin("nihao")
        chinese.type(" ")
        try #require(chinese.document == "你好 ", "\(field): \(chinese.state)")
        chinese.magicKey()
        #expect(chinese.document == "你好 @" && chinese.idle && !chinese.listOpen, "\(field), Chinese: 你好 @: \(chinese.state)")
    }

    @Test(arguments: Start.allTriggers)
    func theCharacterStillReadsTheCharacterBeforeTheCaret(trigger: String) throws {
        for input in Start.inputs {
            let rig = Rig(.readable, trigger: trigger, input: input)
            try Start.check(rig, types: input)
            rig.host.send(.passwordField(false, focus: rig.host.session.fieldSession))
            let wants = rig.host.session.fieldWants(for: Start.Base.key(trigger), given: FieldContext(read: .secure))
            #expect(wants.contains(.beforeCaret), "\(input), \(trigger): \(wants)")
        }
    }
}
