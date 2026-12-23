import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TwoCommandsTextAcceptanceTests {
    typealias Rig = TwoCommandsRig

    struct Written: Sendable, CustomTestStringConvertible {
        let before: String
        let after: String
        let text: String

        init(_ before: String, _ after: String, becomes text: String) { (self.before, self.after, self.text) = (before, after, text) }

        var testDescription: String { (before + "<name>" + after).debugDescription }

        func typed(_ pair: TwoCommands) -> String { before + pair.alsoSecond + after }
    }

    static let pairs = [TwoCommands.some[0], TwoCommands.some[3]]
    static let commands = [
        Written("你好", " 谢谢", becomes: "你好谢谢"), Written("see you.", " tomorrow", becomes: "see you. tomorrow"),
        Written("see you ", " tomorrow", becomes: "see you tomorrow"), Written("你好 ", " 谢谢", becomes: "你好 谢谢"),
        Written("你好", " see you", becomes: "你好 see you"), Written("see you!", " 你好", becomes: "see you! 你好"),
        Written("see you ", " 你好", becomes: "see you 你好"), Written("你好，", " 谢谢", becomes: "你好，谢谢"),
        Written("你好。", " see you", becomes: "你好。 see you"), Written("こんにちは", " またね", becomes: "こんにちはまたね"),
        Written("до завтра", " привет", becomes: "до завтра привет"), Written("see you (", " tomorrow", becomes: "see you ( tomorrow"),
        Written("", " 你好", becomes: "你好"), Written("你好", " ", becomes: "你好"), Written("see you.", " ", becomes: "see you."),
    ]
    static let noCommands = [
        Written("a", " b", becomes: ""), Written("1", " b", becomes: ""), Written("see you", " tomorrow", becomes: ""),
        Written("你好a", " 谢谢", becomes: ""), Written("see you ", "x tomorrow", becomes: ""), Written("see you ", "2 tomorrow", becomes: ""),
        Written("see you ", ", tomorrow", becomes: ""), Written("see you ", ". Tomorrow", becomes: ""), Written("(", ") see you", becomes: ""),
        Written("你好", "，谢谢", becomes: ""), Written("你好", "谢谢", becomes: ""), Written("", ": see you", becomes: ""),
    ]

    @Test(arguments: pairs, commands)
    func theNameGoesAndASpaceOnlyWhereTheTextNeedsNone(_ pair: TwoCommands, _ written: Written) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair)
            try rig.ask(pair.opening + written.typed(pair))
            rig.expectShown(written.text)
            let sent = try rig.sent()
            #expect(rig.rig.requests == 1 && sent.lastUser == written.text, "\(sent.messages)")
            #expect(PresetCommand.allCases.allSatisfy { sent.system.contains($0.defaultPrompt(language: "en")) }, "\(sent.system)")
            rig.type("0")
            #expect(rig.host.document == written.text)
        }
    }

    @Test(arguments: pairs, noCommands)
    func aNameBesideALetterADigitOrAMarkIsText(_ pair: TwoCommands, _ written: Written) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair), text = written.typed(pair)
            try rig.ask(pair.opening + text)
            rig.expectShown(text)
            #expect(rig.rig.requests == 1)
            rig.expectOnlyTheFirst(try rig.sent(), about: text)
            rig.type("0")
            #expect(rig.host.document == text)
            let next = Rig(pair)
            next.open(pair.opening + text + " " + pair.trigger)
            #expect(next.listed.contains(pair.second) && !next.listed.contains(pair.first), "still offered: \(next.listed)")
        }
    }

    @Test(arguments: pairs)
    func theListOpensOnlyWhereANameWouldBeACommand(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            for (before, opens) in Self.commands.map({ ($0.before, true) }) + [("a", false), ("1", false), ("see you", false), ("你好a", false)] {
                let rig = Rig(pair)
                rig.open(pair.opening + before + pair.trigger)
                #expect(rig.listed.contains(pair.second) == opens, "after \(before.debugDescription): \(rig.listed)")
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func theFirstPlaceWhereItIsACommandCounts(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for (written, text) in [("mail a<name>.com <name> tomorrow", "mail a<name>.com tomorrow"), ("你好<name>，<name> 谢谢", "你好<name>，谢谢"),
                                    ("see <name> you <name> tomorrow", "see you <name> tomorrow")] {
                let rig = Rig(pair), text = text.replacingOccurrences(of: "<name>", with: pair.alsoSecond)
                try rig.ask(pair.opening + written.replacingOccurrences(of: "<name>", with: pair.alsoSecond))
                rig.expectShown(text)
                let sent = try rig.sent()
                #expect(rig.rig.requests == 1 && sent.lastUser == text, "\(sent.messages)")
                #expect(PresetCommand.allCases.allSatisfy { sent.system.contains($0.defaultPrompt(language: "en")) }, "\(sent.system)")
            }
        }
    }

    @Test(arguments: pairs)
    func withAKeyCombinationTheNameIsTextInEveryPlace(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for written in Self.commands.prefix(3) {
                let rig = Rig.byChord(pair), text = written.typed(pair)
                try rig.ask(pair.opening + text)
                rig.expectShown(text)
                rig.expectOnlyTheFirst(try rig.sent(), about: text)
            }
        }
    }
}
