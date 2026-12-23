import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct UntoldDigitMarkAcceptanceTests {
    typealias Rig = UntoldDigitRig

    static let numbers = ["3.14", "10:30", "1,000"]
    static let numbersWithTwoMarks = ["12:30:45", "1,234.5"]
    static let marks: [(typed: String, chinese: String)] = [(".", "。"), (",", "，"), (":", "：")]

    static func expect(_ rig: Rig, _ text: String, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(rig.document == text, "\(note)", sourceLocation: sourceLocation)
        #expect(!rig.host.composer.isComposing && rig.host.panel == nil, "\(note): \(rig.host.panel?.rows.map(\.text) ?? [])",
                sourceLocation: sourceLocation)
    }

    @Test(arguments: Rig.Field.withoutTheDigit, [false, true])
    func aNumberStaysOneWhereTheDigitIsNotTold(_ field: Rig.Field, _ readsOnlyWhatIsWanted: Bool) {
        for there in ["", "版本"] {
            for number in Self.numbers {
                let rig = Rig(field, there: there, readsOnlyWhatIsWanted: readsOnlyWhatIsWanted)
                rig.type(number)
                Self.expect(rig, there + number, "\(there.debugDescription) and \(number)")
            }
        }
    }

    @Test(arguments: Rig.Field.withoutTheDigit)
    func aNumberWithTwoMarksStaysOneWhereItsDigitsAreNotTold(_ field: Rig.Field) {
        for there in ["", "版本"] {
            for number in Self.numbersWithTwoMarks {
                let rig = Rig(field, there: there)
                rig.type(number)
                Self.expect(rig, there + number, "\(there.debugDescription) and \(number)")
            }
        }
    }

    @Test(arguments: Rig.Field.withoutTheDigit)
    func aNumberBehindAWordJustTypedStaysOne(_ field: Rig.Field) {
        for number in Self.numbers {
            let rig = Rig(field)
            rig.type("banben " + number)
            Self.expect(rig, "版本" + number, number)
        }
    }

    @Test(arguments: [Rig.Field.silent, .telling], [false, true])
    func aNumberStaysOneWhereNothingOrEverythingIsTold(_ field: Rig.Field, _ readsOnlyWhatIsWanted: Bool) {
        for there in ["", "版本"] {
            for number in Self.numbers + Self.numbersWithTwoMarks {
                let rig = Rig(field, there: there, readsOnlyWhatIsWanted: readsOnlyWhatIsWanted)
                rig.type(number)
                Self.expect(rig, there + number, "\(there.debugDescription) and \(number)")
            }
        }
    }

    @Test(arguments: Rig.Field.withoutText)
    func theMouseWheelBetweenTheDigitAndTheMarkChangesNothing(_ field: Rig.Field) {
        for mark in Self.marks {
            let rig = Rig(field)
            rig.type("3")
            rig.turnTheWheel()
            rig.type(mark.typed)
            rig.turnTheWheel()
            rig.type("14")
            Self.expect(rig, "3" + mark.typed + "14", mark.typed)
        }
    }

    @Test(arguments: Rig.Field.all, [true, false])
    func behindAClickTheMarkIsChinese(_ field: Rig.Field, _ theAppTells: Bool) {
        for mark in Self.marks {
            let rig = Rig(field, there: "版本")
            rig.type("3")
            rig.click(at: 2, theAppTells: theAppTells)
            rig.type(mark.typed)
            Self.expect(rig, "版本" + mark.chinese + "3", mark.typed)
        }
    }

    @Test(arguments: Rig.Field.all)
    func behindAnArrowKeyTheMarkIsChinese(_ field: Rig.Field) {
        for mark in Self.marks {
            let rig = Rig(field, there: "版本")
            rig.type("3")
            rig.arrowLeft(to: 2)
            rig.type(mark.typed)
            Self.expect(rig, "版本" + mark.chinese + "3", mark.typed)
        }
    }

    @Test(arguments: Rig.Field.all)
    func behindChineseTextTheMarkIsChinese(_ field: Rig.Field) {
        for mark in Self.marks {
            let rig = Rig(field, there: "版本")
            rig.type(mark.typed)
            Self.expect(rig, "版本" + mark.chinese, mark.typed)
        }
    }

    @Test(arguments: [Rig.Field.silent, .emptyBox, .textBeforeTheDigits, .telling])
    func behindAWordTypedAfterTheDigitTheMarkIsChinese(_ field: Rig.Field) {
        for mark in Self.marks {
            let rig = Rig(field)
            rig.type("3nihao " + mark.typed)
            Self.expect(rig, "3你好" + mark.chinese, mark.typed)
        }
    }

    @Test(arguments: [Rig.Field.late(keys: 1), .late(keys: 2)])
    func behindAWordThatAPageDoesNotTellYetTheMarkIsChinese(_ field: Rig.Field) {
        for mark in Self.marks {
            let rig = Rig(field)
            rig.type("3nihao " + mark.typed)
            Self.expect(rig, "3你好" + mark.chinese, mark.typed)
        }
    }

    @Test func behindACharacterThatThePagePutsBehindTheDigitTheMarkIsChinese() {
        for mark in Self.marks {
            for (there, put) in [("", "月"), ("版本", "）"), ("版本", "版")] {
                let rig = Rig(.telling, there: there)
                rig.type("3")
                rig.thePagePuts(put)
                rig.type(mark.typed)
                Self.expect(rig, there + "3" + put + mark.chinese, "\(put) and \(mark.typed)")
            }
        }
    }

    @Test func aDigitThatIsToldCountsThoughItWasNotTypedNow() {
        for mark in Self.marks {
            let rig = Rig(.telling, there: "版本3")
            rig.type(mark.typed + "1")
            Self.expect(rig, "版本3" + mark.typed + "1", mark.typed)
        }
    }
}
