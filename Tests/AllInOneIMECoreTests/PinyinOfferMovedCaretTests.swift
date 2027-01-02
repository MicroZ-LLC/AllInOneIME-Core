import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct PinyinOfferMovedCaretTests {
    typealias Rig = PinyinOfferSessionTests.Rig
    static let sentence = "women mingtian kai meeting", chinese = "我们明天开 meeting"
    static let paste = KeyEvent(keyCode: 9, characters: "v", modifiers: .command)

    func rig(_ document: String = "") -> Rig { PinyinOfferSessionTests().rig(document) }
    func inEnglish(_ body: () throws -> Void) async rethrows { try await PinyinOfferSessionTests().inEnglish(body) }

    func clicked(_ r: Rig, then document: String) {
        r.host.send(.pointerDown)
        r.host.document = document
    }

    @Test(arguments: ["women ", "women m", "women mingtian kai"])
    func aClickInTheMiddleOfTheSentenceKeepsItWhole(before: String) async {
        await inEnglish {
            let r = rig("zhang wei ming ")
            r.host.type(before)
            r.host.send(.pointerDown)
            r.write(String(Self.sentence.dropFirst(before.count)))
            #expect(r.host.offer?.text == "Turn into Chinese: \(Self.chinese)")
            #expect(r.take() && r.host.document == "zhang wei ming " + Self.chinese)
        }
    }

    @Test func aLetterAddedInAClickedWord() async {
        await inEnglish {
            let r = rig()
            r.write("women mintian kai")
            clicked(r, then: "women min")
            r.host.type("g")
            clicked(r, then: "women mingtian kai")
            r.write(" meeting")
            #expect(r.take() && r.host.document == Self.chinese)
        }
    }

    @Test func aChosenWordTypedOver() async {
        await inEnglish {
            let r = rig()
            r.write("women shangwu kai")
            clicked(r, then: "women ")
            r.host.type("mingtian")
            clicked(r, then: "women mingtian kai")
            r.write(" meeting")
            #expect(r.take() && r.host.document == Self.chinese)
        }
    }

    @Test(arguments: ["zhang wei ming", "women mingtian kai women mingtian kai", "xiao ming hua said:"])
    func textNobodyTypedStays(there: String) async {
        await inEnglish {
            let r = rig()
            r.write("women mingtian kai")
            clicked(r, then: there)
            r.write(" meeting")
            #expect(r.host.offer == nil && !r.take() && r.host.document == there + " meeting")
        }
    }

    @Test func typedOntoAWordNobodyTyped() async {
        await inEnglish {
            let r = rig()
            r.write("women mingtian kai")
            clicked(r, then: "zhang")
            r.write("weiming mingtian kai")
            #expect(r.host.offer == nil && !r.take() && r.host.document == "zhangweiming mingtian kai")
        }
    }

    @Test func afterAPasteNothingEarlierCounts() async {
        await inEnglish {
            let r = rig()
            r.write("women mingtian kai")
            r.host.press(Self.paste)
            r.host.document = "women mingtian kai"
            r.write(" meeting")
            #expect(r.host.offer == nil && !r.take())
        }
    }

    @Test func anotherFieldKnowsNothingOfIt() async {
        await inEnglish {
            let r = rig()
            r.write("women mingtian kai")
            r.host.send(.blur)
            r.host.focus()
            r.host.document = "women mingtian kai"
            r.host.composer.setInputMode(.english)
            r.write(" meeting")
            #expect(r.host.offer == nil && !r.take())
        }
    }
}
