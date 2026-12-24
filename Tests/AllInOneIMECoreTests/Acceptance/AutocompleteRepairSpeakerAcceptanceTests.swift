import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(FrontContextOn())
struct AutocompleteRepairSpeakerAcceptanceTests {
    struct Line: Sendable, CustomTestStringConvertible {
        let name, text: String
        var testDescription: String { text }

        init(_ name: String, _ rest: String) { (self.name, text) = (name, name + rest) }
    }

    static let yours = [
        Line("김민수", " 오전 10:02 네, 확인했습니다"), Line("김민수", " 오늘 오전 10:02 네"), Line("김민수", " 어제 오후 3:15 좋아요"),
        Line("Anna Schmidt", " heute um 10:02 ja"), Line("Anna Schmidt", " gestern um 9:30 ok"),
        Line("Léa", " aujourd'hui à 10:02 oui"), Line("Léa", " aujourd’hui à 10:02 oui"), Line("Léa", " hier à 18:20 non"),
        Line("José", " hoy a las 10:02 sí"), Line("José", " ayer a la 1:15 vale"), Line("José", " hoje às 10:02 sim"),
        Line("Anna Schmidt", " 10:02 AM yes"), Line("Anna Schmidt", ": yes"),
    ]

    static let notYours = [
        Line("José", " hoy no puedo"), Line("김민수", " 오늘 못 가요"), Line("Anna Schmidt", "-Meyer 10:02 ja"), Line("김민수", "아 오전 10:02 네"),
        Line("Anna Schmidt", "-Meyer heute um 10:02 ja"), Line("Anna Schmidt", " heute nicht"), Line("Léa", " hier soir je dormais"),
        Line("José", " ayer a la tarde no"), Line("José", " hoje não posso"), Line("Léa", "nne hier à 18:20 non"), Line("José", " Luis hoy a las 10:02 sí"),
    ]

    static func sent(_ line: Line, speaker: ChatTranscript.Speaker = .unknown, yourName: String) async -> [String] {
        await AutocompleteChatRequestAcceptanceTests.lines([line.text], speaker: speaker, yourName: yourName)
    }

    @Test(arguments: yours)
    func r5_yourNameThenADayAndATimeIsYourMessage(_ line: Line) async {
        #expect(await Self.sent(line, yourName: line.name) == ["<me>\(line.text)</me>"])
        #expect(await Self.sent(line, yourName: "김민수, Anna Schmidt, José, Léa") == ["<me>\(line.text)</me>"])
        #expect(await Self.sent(line, yourName: "Mia Park") == [line.text])
        #expect(await Self.sent(line, speaker: .them, yourName: line.name) == ["<them>\(line.text)</them>"])
    }

    @Test(arguments: notYours)
    func r5_aDayWithNoTimeOrALongerNameIsNotMarked(_ line: Line) async {
        #expect(await Self.sent(line, yourName: line.name) == [line.text])
    }
}
