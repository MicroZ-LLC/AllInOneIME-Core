import Foundation
import Testing
@testable import AllInOneIMECore

struct CardUnderAClockAcceptanceTests {
    typealias Pairs = NumbersUnderEachOtherAcceptanceTests

    static let phones = ["0571 8888 ####", "0571-8888-####", "010 6552 ####", "139 8888 ####", "139-8888-####", "1398888####"]
    static let clocks = ["14:", "9:", "14：", "Ann 2:", "周三 14：", "8:05:"]
    static let dates = ["12/", "2026/12/", "Tue 12/", "2026-12-"]
    static let labels = ["1:", "1：", "卡1:", "卡1：", "Card 2: ", "No.1:"]
    static let cards = ["4111 1111 1111 1111", "5555 5555 5555 4444", "3782 822463 10005", "6222 5286 1773 0515 457"]

    static func stamps(_ start: String) -> [(text: String, last: String)] {
        let lasts = clocks.contains(start) ? (0..<60).map { String(format: "%02d", $0) } : (1...31).map { String($0) }
        return lasts.map { (start + $0, $0) }
    }

    static func numbers(_ pattern: String, thatMakeACardWith digits: String) -> [String] {
        let open = String(pattern.dropLast(4))
        return (8150..<8180).map { open + String($0) }.filter { Redaction.isCard((digits + $0).compactMap(\.wholeNumberValue)) }
    }

    static func texts(_ start: String, _ pattern: String) -> [(stamp: String, number: String)] {
        stamps(start).flatMap { stamp in
            Set([stamp.last, String(stamp.last.suffix(1))]).sorted().flatMap { numbers(pattern, thatMakeACardWith: $0) }
                .map { number -> (stamp: String, number: String) in (stamp.text, number) }
        }
    }

    static func splits(_ card: String) -> [String] {
        card.indices.filter { card[$0] == " " }.flatMap { gap in
            ["\n", "\r\n"].map { "\(card[..<gap])\($0)\(card[card.index(after: gap)...])" }
        }
    }

    @Test(arguments: [
        ("14:36\n0571 8888 8174", "14:36\n[PHONE_1]"), ("14：36\n0571 8888 8174", "14：36\n[PHONE_1]"),
        ("12/4\n0571 8888 8008", "12/4\n[PHONE_1]"), ("14:36\r\n0571 8888 8174", "14:36\r\n[PHONE_1]"),
        ("14:36 \n0571 8888 8174", "14:36 \n[PHONE_1]"), ("Ann: hi\n14:36\n0571 8888 8174\nBob: ok", "Ann: hi\n14:36\n[PHONE_1]\nBob: ok"),
        ("14:36\n0571 8888 8174\n12/4\n0571 8888 8008", "14:36\n[PHONE_1]\n12/4\n[PHONE_2]"),
    ])
    func theTimeAndTheDateStayAndThePhoneNumberIsHidden(_ text: String, _ wanted: String) throws {
        try Pairs.expectSent(text, wanted)
    }

    @Test(arguments: ["下午3点36", "下午3點36"])
    func aClockInChineseWritingIsAClockToo(_ clock: String) throws {
        try Pairs.expectSent(clock + "\n0571 8888 8174", clock + "\n[PHONE_1]")
    }

    @Test(arguments: clocks + dates, phones)
    func whateverItsLastDigitsMakeWithTheNumberBelow(_ start: String, _ pattern: String) throws {
        let texts = Self.texts(start, pattern)
        try #require(texts.count >= 18, "the premise, numbers that would pass as a card: \(texts.count)")
        let wrong = try texts.compactMap { stamp, number -> String? in
            let text = stamp + "\n" + number, sent = try Pairs.Sent(text)
            return sent.text == stamp + "\n[PHONE_1]" && sent.redaction.restore(sent.text) == text ? nil
                : "\(text.debugDescription) went out as \(sent.text.debugDescription)"
        }
        #expect(wrong.isEmpty, "\(wrong.count) of \(texts.count): \(wrong.prefix(8))")
    }

    @Test(arguments: clocks + dates)
    func wherePhoneNumbersAreNotHiddenNothingIsHidden(_ start: String) throws {
        for (stamp, number) in Self.texts(start, "0571 8888 ####") {
            let text = stamp + "\n" + number
            var redaction = try #require(Redaction(RedactionSettings(enabled: true, phones: false)))
            let sent = redaction.hide(text)
            #expect(sent == text && redaction.count == 0, "\(text.debugDescription) went out as \(sent.debugDescription)")
        }
    }

    @Test(arguments: clocks + dates, cards)
    func aCardUnderItThatALineBreakCutsIsHiddenWhole(_ start: String, _ card: String) throws {
        for stamp in Self.stamps(start) {
            for split in Self.splits(card) { try Pairs.expectSent(stamp.text + "\n" + split, stamp.text + "\n[CARD_1]") }
        }
    }

    @Test(arguments: labels, cards)
    func aLabelIsNoClockTheCardIsHiddenWhole(_ label: String, _ card: String) throws {
        for text in [card] + Self.splits(card) {
            let sent = try Pairs.Sent(label + text), hidden = sent.redaction.hidden
            #expect(hidden.map(\.value) == [text] && sent.text == label + (hidden.first?.placeholder ?? ""),
                    "\((label + text).debugDescription) went out as \(sent.text.debugDescription)")
            #expect(sent.redaction.restore(sent.text) == label + text)
        }
    }
}
