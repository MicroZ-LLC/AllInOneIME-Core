import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct InlineAnswer082AddedAcceptanceTests {
    typealias Session = InlineAnswer082Session

    static let answers: [(typed: String, ghost: String)] = [
        ("3+5=", "8"), ("一共 3+5=", "8"), ("23 * 17 =", " 391"), ("The total is 12.5*4=", "50"), ("（1+2）×3＝", "9"), ("first line\n6*7=", "42"),
        ("一共😀 3+5=", "8"), ("cafe\u{301}  3+5=", "8"), ("5英里", "（8 公里）"), ("我跑了 5 miles", "（8 公里）"), ("We ran 5 miles", " (8 km)"),
        ("Call at 3pm UTC", " (11:00 PM in Beijing)"), ("created at 1766448000", " (2025-12-23 08:00)"), ("399 打八折", " = 319.2"),
        ("15% of 230", " = 34.5"), ("一共 480 三个人分", "，每人 160"), ("9:30 到 11:15", "（1 小时 45 分钟）"), ("9am to 5pm", " (8 h)"),
        ("3200 元，大写：", "叁仟贰佰元整"), ("我的邮箱", "：chen@example.com"), ("我的邮箱是", "chen@example.com"), ("my email is", " chen@example.com"),
    ]

    static func rig() -> Session.Rig { Session.rig { $0.accountMail = { InlineAnswer082.mail } } }

    static func tabOnlyAdds(_ r: Session.Rig, _ typed: String, _ ghost: String, before rest: String = "", in field: FieldContext? = nil) {
        var put: [FakeHost.Insertion] = []
        r.host.inserted = { put.append($0) }
        let handled = if let field { r.host.press(FakeHost.tab, with: field) } else { r.host.press(FakeHost.tab) }
        r.host.inserted = nil
        #expect(handled, "\(typed)")
        #expect(put.map(\.text) == [ghost] && put.map(\.replaced) == [""] && put.map(\.dropped) == [false], "\(typed): \(put)")
        #expect(Array(r.host.document.utf16) == Array((typed + ghost + rest).utf16), "\(typed) became \(r.host.document)")
        #expect(r.host.ghost == nil, "\(typed)")
    }

    @Test(arguments: answers)
    func tabAddsExactlyWhatIsShownAndWhatWasTypedStays(_ typed: String, _ ghost: String) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig()
            Session.shows(r, typed, ghost)
            Self.tabOnlyAdds(r, typed, ghost)
        }
    }

    @Test(arguments: answers)
    func shiftTabIsTheAppsAndChangesNothing(_ typed: String, _ ghost: String) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig()
            Session.shows(r, typed, ghost)
            Session.leavesToTheApp(r, Session.shiftTab)
            #expect(Array(r.host.document.utf16) == Array(typed.utf16))
            Session.leavesToTheApp(r, FakeHost.tab)
        }
    }

    @Test func aDateIsAddedToo() async throws {
        try await withInterfaceLanguage("en") {
            for typed in ["我们3天后", "See you in 3 days"] {
                let r = Self.rig()
                r.host.type(typed)
                let ghost = try #require(r.host.ghost, "\(typed)")
                #expect(ghost.hasPrefix("（") && ghost.hasSuffix("）") || ghost.hasPrefix(" (") && ghost.hasSuffix(")"), "\(ghost)")
                r.clock.advance(0.5)
                Self.tabOnlyAdds(r, typed, ghost)
            }
        }
    }

    @Test(arguments: [false, true])
    func typedKeyByKeyItIsTheSame(_ readsWhatIsWanted: Bool) async {
        await withInterfaceLanguage("en") {
            for (typed, ghost) in [("3+5=", "8"), ("5英里", "（8 公里）"), ("我的邮箱", "：chen@example.com")] {
                let r = Self.rig()
                r.host.readsWhatIsWanted = readsWhatIsWanted
                r.host.type(typed)
                #expect(r.host.ghost == ghost, "\(typed)")
                r.clock.advance(0.5)
                Self.tabOnlyAdds(r, typed, ghost)
            }
        }
    }

    @Test func theLinesAfterTheCaretStay() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig()
            r.host.document = "3+5\napples"
            r.host.caretOffset = 3
            r.host.type("=")
            #expect(r.host.ghost == "8")
            r.clock.advance(0.5)
            Self.tabOnlyAdds(r, "3+5=", "8", before: "\napples")
        }
    }

    @Test(arguments: ["3+5=", "5英里", "my email is", "399 打八折"])
    func eitherKeyRightAsItAppearsIsTheApps(_ typed: String) async {
        await withInterfaceLanguage("en") {
            for key in [FakeHost.tab, Session.shiftTab] {
                let r = Self.rig()
                r.host.type(typed)
                #expect(r.host.ghost != nil)
                r.clock.advance(0.05)
                Session.leavesToTheApp(r, key)
                #expect(r.host.document == typed)
            }
        }
    }

    @Test func anAISuggestionsShiftTabStaysTheApps() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type("Hello wor")
            r.pauseEnds(expecting: "x")
            #expect(r.host.ghost == "ld, how are you?")
            r.clock.advance(0.5)
            #expect(!r.host.press(Session.shiftTab))
            #expect(r.host.document == "Hello wor")
        }
    }
}

@Suite(.serialized)
struct InlineAnswer082NoCaretAcceptanceTests {
    typealias Session = InlineAnswer082Session
    typealias Added = InlineAnswer082AddedAcceptanceTests

    static let answers = [
        ("3+5=", "8"), ("23 * 17 =", " 391"), ("5英里", "（8 公里）"), ("399 打八折", " = 319.2"), ("9am to 5pm", " (8 h)"), ("我的邮箱", "：chen@example.com"),
    ]

    static func told(_ r: Session.Rig, text: Bool) -> FieldContext {
        text ? FieldContext(read: [.secure, .text], text: FieldText(before: r.host.document, after: "")) : FieldContext(read: [.secure])
    }

    static func type(_ typed: String, tellsText: Bool, _ r: Session.Rig) {
        r.host.reading = FakeHost.FieldReads(context: { told(r, text: tellsText) }, text: { _ in nil })
        r.host.press(FakeHost.enter, with: told(r, text: tellsText))
        for character in typed {
            let key = character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character))
            r.host.press(key, with: told(r, text: tellsText))
        }
        r.clock.advance(0.5)
    }

    @Test(arguments: [false, true])
    func tabAddsTheSame(_ tellsText: Bool) async {
        await withInterfaceLanguage("en") {
            for (typed, ghost) in Self.answers {
                let r = Added.rig()
                Self.type(typed, tellsText: tellsText, r)
                #expect(r.host.ghost == ghost, "\(typed)")
                Added.tabOnlyAdds(r, typed, ghost, in: Self.told(r, text: tellsText))
            }
        }
    }

    @Test(arguments: [false, true])
    func shiftTabIsTheApps(_ tellsText: Bool) async {
        await withInterfaceLanguage("en") {
            for (typed, ghost) in Self.answers {
                let r = Added.rig()
                Self.type(typed, tellsText: tellsText, r)
                #expect(r.host.ghost == ghost, "\(typed)")
                #expect(!r.host.press(Session.shiftTab, with: Self.told(r, text: tellsText)))
                #expect(r.host.document == typed && r.host.ghost == nil)
            }
        }
    }
}

@Suite(.serialized)
struct InlineAnswer082TakenAcceptanceTests {
    typealias Session = InlineAnswer082Session
    typealias Before = InlineAnswer079Session

    static func nineNotTaken(_ r: Session.Rig) {
        for number in 1...9 { #expect(Before.notTaken(r, "\(number)00 打八折") == " = \(number * 80)", "\(number) of nine") }
    }

    @Test func commandZRightAfterTabIsTheAppsAndItIsNotTaken() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            Self.nineNotTaken(r)
            Session.shows(r, "2000 打八折", " = 1600")
            Session.takes(r, leaving: "2000 打八折 = 1600")
            r.clock.advance(1)
            #expect(!r.host.press(Before.undo), "the app undoes it")
            #expect(Before.notTaken(r, "3000 打八折") == nil, "ten in a row not taken")
        }
    }

    @Test func oneTakenStartsTheCountAgain() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            Self.nineNotTaken(r)
            Session.shows(r, "2000 打八折", " = 1600")
            Session.takes(r, leaving: "2000 打八折 = 1600")
            Self.nineNotTaken(r)
            #expect(Before.notTaken(r, "3000 打八折") == " = 2400", "nine since the one taken")
            #expect(Before.notTaken(r, "4000 打八折") == nil)
        }
    }

    @Test func aNewKindStopsAfterTenNotTakenAndTheOthersGoOn() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            for number in 1...10 { #expect(Before.notTaken(r, "\(number)00 打八折") == " = \(number * 80)") }
            #expect(Before.notTaken(r, "1100 打八折") == nil)
            #expect(Before.notTaken(r, "3+5=") == "8")
            #expect(Before.notTaken(r, "9am to 5pm") == " (8 h)")
        }
    }

    @Test func aNewKindIsWavedAwayWithEsc() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            Session.shows(r, "399 打八折", " = 319.2")
            #expect(r.host.press(FakeHost.escape))
            #expect(r.host.ghost == nil && r.host.document == "399 打八折")
            r.host.press(Before.delete)
            r.host.document = "399 打八"
            r.host.type("折")
            #expect(r.host.ghost == nil, "the one waved away")
        }
    }
}
