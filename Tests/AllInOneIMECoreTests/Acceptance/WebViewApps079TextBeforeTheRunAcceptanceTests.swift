import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct WebViewApps079TextBeforeTheRunAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests
    typealias Typist = Backspace.Typist
    typealias Shows = Backspace.Shows

    static func typist(_ field: Magic.Field, _ shows: Shows, there: String, keys: [String], trigger: String = "@",
                       input: Language = .english, sourceLocation: SourceLocation = #_sourceLocation) throws -> Typist {
        let typist = Typist(field, shows, trigger: trigger, input: input)
        try Magic.check(typist.rig, types: input, sourceLocation: sourceLocation)
        typist.host.document = there
        Backspace.run(keys, in: typist)
        return typist
    }

    static func said(_ field: Magic.Field, _ shows: Shows, _ there: String, _ keys: [String], _ then: String) -> String {
        "\(field), \(shows): \(String(reflecting: there)) there, \(keys.joined(separator: " ")) \(then)"
    }

    static let endsWithWhatWasTakenOut: [(there: String, keys: [String])] = [
        ("100", ["0", "⌫"]), ("hello", ["o", "⌫"]), ("ab", ["b", "c", "⌫", "⌫"]), ("hi ", [" ", "⌫"]), ("1", ["1", "⌫"]),
    ]

    @Test(arguments: Backspace.reads)
    func aTruthfulFieldIsBelievedAfterTextAlreadyThere(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            for (there, keys) in Self.endsWithWhatWasTakenOut {
                let typist = try Self.typist(field, .truthful, there: there, keys: keys, trigger: trigger)
                try #require(typist.host.document == there, "the premise, the field tells \(typist.state)")
                typist.magicKey()
                #expect(typist.host.document == there + trigger && typist.typedItsOwn(trigger),
                        "\(Self.said(field, .truthful, there, keys, trigger)): \(typist.state)")
            }
            let typed = Magic.character(trigger, in: .chinese)
            let chinese = try Self.typist(field, .truthful, there: "100", keys: ["0", "⌫"], trigger: trigger, input: .chinese)
            chinese.magicKey()
            #expect(chinese.host.document == "100" + typed && chinese.typedItsOwn(typed),
                    "\(Self.said(field, .truthful, "100", ["0", "⌫"], trigger)), Chinese: \(chinese.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func behindTheBackspaceTheTextAlreadyThereCounts(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for (there, keys) in Self.endsWithWhatWasTakenOut + [("x", ["1", "⌫"])] {
                let typist = try Self.typist(field, shows, there: there, keys: keys, trigger: trigger)
                typist.magicKey()
                #expect(typist.typedItsOwn(trigger), "\(Self.said(field, shows, there, keys, trigger)): \(typist.state)")
            }
            let typed = Magic.character(trigger, in: .chinese)
            let chinese = try Self.typist(field, shows, there: "100", keys: ["0", "⌫"], trigger: trigger, input: .chinese)
            chinese.magicKey()
            #expect(chinese.typedItsOwn(typed), "\(Self.said(field, shows, "100", ["0", "⌫"], trigger)), Chinese: \(chinese.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.allCases)
    func inAnEmptyFieldTheMemoryStillDecides(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for keys in [["0", "⌫"], ["1", "2", "⌫", "⌫"], [" ", "⌫"]] {
                let typist = try Self.typist(field, shows, there: "", keys: keys, trigger: trigger)
                typist.magicKey()
                #expect(typist.listOpen, "\(Self.said(field, shows, "", keys, trigger)): \(typist.state)")
            }
            let kept = try Self.typist(field, shows, there: "", keys: ["1", "2", "⌫"], trigger: trigger)
            kept.magicKey()
            #expect(kept.typedItsOwn(trigger), "\(Self.said(field, shows, "", ["1", "2", "⌫"], trigger)): \(kept.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.allCases)
    func atALineStartAlreadyThereTheListOpens(field: Magic.Field, shows: Shows) throws {
        for keys in [["1", "⌫"], ["a", "b", "⌫", "⌫"]] {
            let typist = try Self.typist(field, shows, there: "hello\n", keys: keys)
            typist.magicKey()
            #expect(typist.listOpen, "\(Self.said(field, shows, "hello\n", keys, "@")): \(typist.state)")
        }
    }

    static let behindGetsWrong: [(there: String, keys: [String], ascii: Bool)] = [
        ("", ["1", "⌫"], false), ("", ["1", "2", "⌫", "⌫"], false), ("", [" ", "1", "⌫"], false),
        ("", ["1", " ", "⌫"], true), ("好", ["1", "⌫"], false),
    ]
    static let behindGetsRight: [(there: String, keys: [String], ascii: Bool)] = [
        ("100", ["0", "⌫"], true), ("1", ["1", "⌫"], true), ("", ["1", "2", "⌫"], true),
    ]
    static let marks = [(".", "。"), (",", "，")]

    static func punctuate(_ typist: Typist, _ mark: (ascii: String, chinese: String), ascii: Bool) -> Bool {
        typist.rig.type(mark.ascii)
        return typist.rig.idle && typist.host.document.hasSuffix(ascii ? mark.ascii : mark.chinese)
    }

    @Test(arguments: Backspace.reads)
    func digitPunctuationInATruthfulField(field: Magic.Field) throws {
        for mark in Self.marks {
            for (there, keys, ascii) in Self.behindGetsWrong + Self.behindGetsRight {
                let typist = try Self.typist(field, .truthful, there: there, keys: keys, input: .chinese)
                #expect(Self.punctuate(typist, mark, ascii: ascii),
                        "\(Self.said(field, .truthful, there, keys, mark.0)), \(ascii ? "ASCII" : "Chinese") wanted: \(typist.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func digitPunctuationBehindTheBackspaceFollowsTheMemory(field: Magic.Field, shows: Shows) throws {
        for mark in Self.marks {
            for (there, keys, ascii) in Self.behindGetsWrong {
                let typist = try Self.typist(field, shows, there: there, keys: keys, input: .chinese)
                #expect(Self.punctuate(typist, mark, ascii: ascii),
                        "\(Self.said(field, shows, there, keys, mark.0)), \(ascii ? "ASCII" : "Chinese") wanted: \(typist.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func digitPunctuationBehindTheBackspaceKeepsWhatIsRight(field: Magic.Field, shows: Shows) throws {
        for mark in Self.marks {
            for (there, keys, ascii) in Self.behindGetsRight {
                let typist = try Self.typist(field, shows, there: there, keys: keys, input: .chinese)
                #expect(Self.punctuate(typist, mark, ascii: ascii),
                        "\(Self.said(field, shows, there, keys, mark.0)), ASCII wanted: \(typist.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func digitPunctuationAfterAClickTheFieldDecides(field: Magic.Field, shows: Shows) throws {
        for mark in Self.marks {
            let typist = try Self.typist(field, shows, there: "", keys: ["1", "⌫"], input: .chinese)
            typist.rig.clickInTheField()
            try #require(typist.host.document == "1", "the premise: the field still tells 1")
            #expect(Self.punctuate(typist, mark, ascii: true), "\(field), \(shows): 1 ⌫, a click, \(mark.0): \(typist.state)")
        }
    }
}
