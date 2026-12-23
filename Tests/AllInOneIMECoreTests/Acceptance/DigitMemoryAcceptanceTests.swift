import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct DigitMemoryAcceptanceTests {
    typealias Rig = DigitMemoryRig

    static let numbers = ["3.14", "10:30", "1,000", "12:00:59", "1,234.56"]

    @Test(arguments: Rig.Field.allCases, Rig.moves)
    func behindAChineseWordEachMarkGoesInAtOnceAsTheChineseOne(_ field: Rig.Field, _ move: Rig.Move) throws {
        for mark in Rig.marks {
            let rig = Rig(field, move.start)
            rig.type(move.digits)
            try #require(rig.engine.remembersDigit, "the premise: the engine saw the digit go through")
            rig.move(move)
            rig.type(mark.typed)
            rig.expectPutIn(move.after(mark.chinese), "\(move.digits), \(move.name), \(mark.typed)")
        }
    }

    @Test(arguments: Rig.Field.allCases, Rig.marks.map(\.typed))
    func aLineADigitAndAClickBehindTheWordAbove(_ field: Rig.Field, _ mark: String) throws {
        let chinese = try #require(Rig.marks.first { $0.typed == mark }?.chinese)
        let rig = Rig(field)
        rig.type("nihao \n5")
        try #require(rig.shown == "你好\n5|" && rig.engine.remembersDigit, "the premise: \(rig.shown)")
        rig.move(Rig.Move("a click", "", "", "你好|\n5", .mouse))
        rig.type(mark)
        rig.expectPutIn("你好\(chinese)|\n5", "你好 Return 5, a click behind 你好, \(mark)")
        rig.type("hao 3.14")
        rig.expectPutIn("你好\(chinese)好3.14|\n5", "typing goes on after \(mark)")
    }

    @Test(arguments: Rig.Field.allCases, numbers)
    func aNumberTypedElsewhereDoesNotChangeTheMark(_ field: Rig.Field, _ number: String) {
        for mark in Rig.marks {
            let rig = Rig(field, "你好\n|")
            rig.type(number)
            rig.move(Rig.Move("a click", "", "", "你好|\n\(number)", .mouse))
            rig.type(mark.typed)
            rig.expectPutIn("你好\(mark.chinese)|\n\(number)", "\(number), a click behind 你好, \(mark.typed)")
        }
    }

    @Test(arguments: Rig.Field.allCases, numbers)
    func aNumberComesOutAsTypedWithNothingLeftWaiting(_ field: Rig.Field, _ number: String) {
        let rig = Rig(field, "今天|")
        var typed = "今天"
        for character in number {
            rig.type(String(character))
            typed.append(character)
            rig.expectPutIn(typed + "|", "\(number): \(character)")
        }
    }

    @Test(arguments: Rig.Field.allCases, 0...9)
    func directlyBehindADigitEachMarkIsTheASCIIOne(_ field: Rig.Field, _ digit: Int) {
        for mark in Rig.marks {
            let rig = Rig(field, "你好|")
            rig.type("\(digit)\(mark.typed)")
            rig.expectPutIn("你好\(digit)\(mark.typed)|", "\(digit)\(mark.typed)")
            #expect(rig.engine.askedWhileComposing.isEmpty, "\(digit)\(mark.typed): the engine was told to forget the digit before the caret")
        }
    }

    @Test(arguments: Rig.Field.told, Rig.marks.map(\.typed))
    func behindADigitTheCaretWasMovedToTheMarkIsTheASCIIOne(_ field: Rig.Field, _ mark: String) {
        let clicked = Rig(field, "7\n|")
        clicked.type("5")
        clicked.move(Rig.Move("a click", "", "", "7|\n5", .mouse))
        clicked.type(mark)
        clicked.expectPutIn("7\(mark)|\n5", "a click behind 7, \(mark)")

        let returned = Rig(field, "你好|")
        returned.type("5")
        returned.move(Rig.Move("←", "", "", "你好|5", .key(Rig.arrow(VirtualKey.left), times: 1)))
        returned.move(Rig.Move("→", "", "", "你好5|", .key(Rig.arrow(VirtualKey.right), times: 1)))
        returned.type(mark)
        returned.expectPutIn("你好5\(mark)|", "← and → back behind 5, \(mark)")
    }

    @Test(arguments: Rig.Field.told, Rig.marks.map(\.typed))
    func behindAWordOnceTheDigitIsTakenBackTheMarkIsTheChineseOne(_ field: Rig.Field, _ mark: String) throws {
        let chinese = try #require(Rig.marks.first { $0.typed == mark }?.chinese)
        let rig = Rig(field, "你好|")
        rig.type("5")
        rig.move(Rig.Move("⌘Z", "", "", "你好|", .key(k("z", mods: .command), times: 1)))
        rig.type(mark)
        rig.expectPutIn("你好\(chinese)|", "5, ⌘Z, \(mark)")
    }

    @Test(arguments: Rig.Field.allCases)
    func theEngineIsAskedToForgetOnlyAtAMarkKeyAndNeverWhileComposing(_ field: Rig.Field) {
        let rig = Rig(field, "你好\n|")
        for move in Rig.moves {
            rig.type("5")
            rig.move(Rig.Move(move.name, "", "", "你好|\n5", move.way))
        }
        rig.type("nihao hao2jintian1 ?!")
        rig.press(FakeHost.enter)
        rig.press(backspaceKey)
        rig.press(FakeHost.escape)
        #expect(rig.engine.askedWhileComposing.isEmpty, "asked at \(rig.askedAt) and \(rig.engine.askedWhileComposing.count) times in all, no mark typed")
        for mark in Rig.marks {
            rig.type("5")
            rig.move(Rig.Move("a click", "", "", "你好|\n5", .mouse))
            rig.type("\(mark.typed)nihao\(mark.typed)hao \(mark.typed)5\(mark.typed)1?")
        }
        #expect(!rig.askedAt.isEmpty && Set(rig.askedAt).isSubset(of: DigitMemoryEngine.separators.map(String.init)), "asked at \(rig.askedAt)")
        #expect(rig.askedAt.count == rig.engine.askedWhileComposing.count, "asked while no key was handled")
        #expect(!rig.engine.askedWhileComposing.contains(true), "asked while something was being composed, at \(rig.askedAt)")
    }
}
