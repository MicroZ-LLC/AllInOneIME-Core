import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteChatCutAcceptanceTests {
    typealias Hidden = AutocompleteChatHiddenAcceptanceTests

    static let handedAtMost = 700
    static let phrase = "Project Falcon"
    static let addresses = (10..<30).map { "someone\($0)@example.com" }.joined(separator: " ")
    static let numbers = (10..<18).map { "+1 415 555 01\($0)" }.joined(separator: ", ")

    static func message(_ start: String, end: String, characters: Int = handedAtMost) -> String {
        let text = start + " is late " + addresses + " " + numbers + " " + String(repeating: "fine ", count: 60)
        return String(text.prefix(characters - end.count - 1)) + "." + end
    }

    static func expectTheRestWent(_ sent: AutocompleteChatSent, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(sent.conversation.count == 1 && sent.user.contains("[EMAIL_20]") && sent.user.contains("[PHONE_8]"), "\(sent.user)",
                sourceLocation: sourceLocation)
        #expect(sent.conversation.last?.hasSuffix(".</them>") == true, "\(sent.user)", sourceLocation: sourceLocation)
    }

    static let starts = [" ", "  ", "\n", "\r\n", " \n ", "\t", "\u{A0}", "\u{3000}"]
    static let ends = ["", " ", "\n", " \n"]

    @Test(arguments: starts, ends)
    func aPieceBehindWhiteSpaceAtTheCutDoesNotGo(start: String, end: String) async {
        let text = Self.message(start + "Falcon", end: end)
        #expect(text.count == Self.handedAtMost)
        let sent = await Hidden.sent([text])
        #expect(!sent.body.lowercased().contains("falcon"), "\(sent.user.prefix(80))")
        Self.expectTheRestWent(sent)
    }

    @Test(arguments: ends.filter { !$0.isEmpty })
    func aPieceOfAnyLengthDoesNotGoWhereTheMessageEndsInWhiteSpace(end: String) async {
        for length in 1..<Self.phrase.count {
            let piece = String(Self.phrase.suffix(length)), text = Self.message(piece, end: end)
            #expect(text.count == Self.handedAtMost)
            let sent = await Hidden.sent([text])
            #expect(!sent.body.contains(piece.trimmingCharacters(in: .whitespaces) + " is late"), "\(piece): \(sent.user.prefix(80))")
            Self.expectTheRestWent(sent)
        }
    }

    @Test func aPieceBehindWhiteSpaceDoesNotGoFromTheField() async {
        await withInterfaceLanguage("en") {
            let message = ChatTranscript.Message(speaker: .them, text: Self.message("\nFalcon", end: "\n"))
            let rig = AutocompleteChatRig.readInTime({ AutocompleteChatRig(words: [Self.phrase], messages: [message]) }, { rig in
                rig.type(AutocompleteChatToday.draft)
                rig.pauseEndsAndAnswerComes()
            })
            #expect(rig.requests.count == 1 && rig.user.contains("[EMAIL_20]"), "\(rig.user)")
            #expect(!rig.requests.contains { $0.lowercased().contains("falcon") }, "\(rig.user.prefix(80))")
        }
    }

    @Test(arguments: [("", ""), (" ", ""), ("\n", "\n"), ("", " ")])
    func aCompleteShorterMessageGoesWhole(start: String, end: String) async {
        let text = Self.message(start + "Falcon", end: end, characters: Self.handedAtMost - 1)
        #expect(text.count == Self.handedAtMost - 1)
        let sent = await Hidden.sent([text])
        #expect(sent.conversation.first?.hasPrefix("<them>Falcon is late [EMAIL_1] [EMAIL_2] ") == true, "\(sent.user.prefix(80))")
        Self.expectTheRestWent(sent)
        let short = await Hidden.sent([start + "Falcon is late" + end])
        #expect(short.conversation == ["<them>Falcon is late</them>"])
    }
}
