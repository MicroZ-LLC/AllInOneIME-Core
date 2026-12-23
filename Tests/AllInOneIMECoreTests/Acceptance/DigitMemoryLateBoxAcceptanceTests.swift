import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct DigitMemoryLateBoxAcceptanceTests {
    typealias Rig = DigitMemoryRig

    struct Told: Sendable, CustomTestStringConvertible {
        var start: String
        var digits: String
        var box: String
        var testDescription: String { "\(start.debugDescription), \(digits) typed, the box tells \(box.debugDescription)" }

        init(_ start: String, _ digits: String, _ box: String) { (self.start, self.digits, self.box) = (start, digits, box) }
    }

    static let whatStoodThere = [
        Told("共", "3", "共"), Told("共", "12", "共"), Told("", "3", ""), Told("第一行\n", "3", "第一行\n"), Told("共 ", "3", "共 "),
        Told("abc", "3", "abc"), Told("共3元", "5", "共3元"), Told("3。", "14", "3。"),
    ]
    static let nothing = [Told("共", "3", ""), Told("共", "12", ""), Told("第一行\n", "3", ""), Told("abc", "2026", "")]
    static let theDigit = [Told("共", "3", "共3"), Told("共", "12", "共12"), Told("共", "12", "共1"), Told("", "3", "3"), Told("", "10", "1")]
    static let another = [
        Told("", "3", "3元"), Told("共", "3", "共3元"), Told("共", "12", "共12元"), Told("共", "3", "好"), Told("", "3", "元"),
        Told("共", "3", "共3）"), Told("abc", "3", "abc3元"),
    ]

    private func typed(_ told: Told, _ field: Rig.Field) throws -> Rig {
        let rig = Rig(field, told.start + "|")
        rig.type(told.digits)
        try #require(rig.shown == told.start + told.digits + "|" && rig.engine.remembersDigit, "the premise (the digits go in): \(rig.shown)")
        rig.show(told.box + "|")
        return rig
    }

    @Test(arguments: Rig.Field.told, whatStoodThere + nothing + theDigit)
    func behindADigitJustTypedTheMarkIsTheASCIIOne(_ field: Rig.Field, _ told: Told) throws {
        for mark in Rig.marks {
            let rig = try typed(told, field)
            rig.type(mark.typed)
            rig.expectPutIn(told.box + mark.typed + "|", "\(told), \(mark.typed)")
        }
    }

    @Test(arguments: Rig.Field.told, another)
    func behindAnotherCharacterThatTheBoxTellsTheMarkIsTheChineseOne(_ field: Rig.Field, _ told: Told) throws {
        for mark in Rig.marks {
            let rig = try typed(told, field)
            rig.type(mark.typed)
            rig.expectPutIn(told.box + mark.chinese + "|", "\(told), \(mark.typed)")
        }
    }

    @Test(arguments: Rig.Field.told, DigitMemoryAcceptanceTests.numbers)
    func aNumberTypedFasterThanTheBoxTellsComesOutAsTyped(_ field: Rig.Field, _ number: String) {
        for start in ["共", "", "第一行\n"] {
            for late in 0...3 {
                let rig = Rig(field, start + "|")
                var texts = [start]
                for character in number {
                    let box = texts[max(0, texts.count - 1 - late)]
                    rig.show(box + "|")
                    rig.type(String(character))
                    rig.expectPutIn(box + String(character) + "|", "\(start)\(number), the box \(late) keys late, \(character)")
                    texts.append(texts[texts.count - 1] + String(character))
                }
            }
        }
    }
}
