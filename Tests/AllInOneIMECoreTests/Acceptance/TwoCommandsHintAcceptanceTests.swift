import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TwoCommandsHintAcceptanceTests {
    typealias Rig = TwoCommandsRig

    struct Spoken: Sendable, CustomTestStringConvertible {
        let text: String
        let hint: String
        let asked: String

        var testDescription: String { text }
    }

    static let texts = [
        Spoken(text: "The board meets on Thursday.", hint: "⏎ → translate to Chinese", asked: "Target language: Simplified Chinese."),
        Spoken(text: "董事会周四开会。", hint: "⏎ → translate to English", asked: "Target language: English."),
        Spoken(text: "你好", hint: "⏎ → translate to English", asked: "Target language: English."),
        Spoken(text: "理事会は木曜日に開かれます。", hint: "⏎ → translate to Chinese, English",
               asked: "Target languages, in this order: Simplified Chinese, English."),
    ]

    @Test(arguments: TwoCommands.some, texts)
    func theHintNamesTheLanguageTheRequestGoesTo(_ pair: TwoCommands, _ spoken: Spoken) async throws {
        try await withInterfaceLanguage("en") {
            let alone = pair.trigger + pair.name(.translate) + " "
            for (names, note) in [(alone, "the premise: @translate alone"), (pair.written + " ", "both commands")] {
                for selecting in [false, true] {
                    let rig = Rig(pair)
                    if selecting { rig.select(spoken.text) }
                    rig.open(names + (selecting ? "" : spoken.text))
                    #expect(rig.hint == spoken.hint, "\(note), selecting \(selecting)")
                    try rig.act()
                    let sent = try rig.sent()
                    #expect(sent.system.contains(spoken.asked), "\(note), selecting \(selecting): \(sent.system)")
                }
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func theNameHasNoSayInTheLanguageOfAShortText(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for selecting in [false, true] {
                let rig = Rig(pair) { $0.outputLanguages = [.english] }
                if selecting { rig.select("你好") }
                rig.open(pair.written + " " + (selecting ? "" : "你好"))
                #expect(rig.hint == "⏎ → translate to English", "selecting \(selecting)")
                try rig.act()
                #expect(try rig.sent().system.contains("Target language: English."), "selecting \(selecting)")
                try rig.expectOnlyRequest(about: "你好")
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func withoutATextAndASelectionItAsksForOne(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            func hint(_ rig: Rig, _ names: String) -> String? {
                rig.open(names)
                return rig.hint
            }
            let alone = hint(Rig(pair), pair.opening)
            #expect(alone?.hasPrefix("Write something, or ") == true, "the premise: \(alone ?? "-")")
            #expect(hint(Rig(pair), pair.written + " ") == alone)
            #expect(hint(Rig(pair) { $0.outputLanguages = [.english] }, pair.written + " ") == alone)
            let asText = hint(Rig.byChord(pair), pair.written + " ")
            #expect(asText != nil && asText != alone, "with a key combination the name is a text: \(asText ?? "-")")
        }
    }
}
