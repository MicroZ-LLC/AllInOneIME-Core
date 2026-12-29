import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite struct InlineAnswer082InPlaceWordingAcceptanceTests {
    static let zones = "7:00 AM next day in Beijing"

    @Test(arguments: [
        ("3+5=", "8", "8"), ("23 * 17 =", " 391", "391"), ("一共 3+5=", "8", "8"), ("3+5＝", "8", "8"), ("2-5=", "-3", "-3"),
    ])
    func aSumGoesInItsPlace(_ before: String, _ text: String, _ alone: String) {
        InlineAnswer082.expect(before, .sum, text, alone: alone, replaces: true)
    }

    @Test(arguments: [
        ("5英里", .unit, "（8 公里）", "8 公里"), ("5 miles", .unit, " (8 km)", "8 km"),
        ("3pm PST", .timeZone, " (\(zones))", zones), ("美西时间下午3点", .timeZone, "（北京时间次日 7:00）", "北京时间次日 7:00"),
        ("3天后", .date, "（2027年1月1日）", "2027年1月1日"), ("下周三", .date, "（2027年1月6日）", "2027年1月6日"),
        ("1766448000", .timestamp, " (2025-12-23 08:00)", "2025-12-23 08:00"),
        ("时间戳 1766448000", .timestamp, "（2025-12-23 08:00）", "2025-12-23 08:00"),
    ] as [(String, InlineAnswer.Kind, String, String)])
    func theOthersOfTodayAreAddedWithoutBracketsWhenAlone(_ before: String, _ kind: InlineAnswer.Kind, _ text: String, _ alone: String) {
        InlineAnswer082.expect(before, kind, text, alone: alone)
    }

    @Test func aDateAloneHasNoYearWithinTheYear() {
        let friday = InlineAnswer082.setting(now: InlineAnswer079.date(2027, 1, 1))
        InlineAnswer082.expect("5天后", .date, "（1月6日）", alone: "1月6日", friday)
    }

    @Test(arguments: ["in 3 days", "See you in 2 weeks", "3 days from now"])
    func anEnglishDateAloneIsItsTextWithoutTheBrackets(_ before: String) throws {
        let answer = try #require(InlineAnswer082.answer(before))
        #expect(answer.kind == .date && !answer.replaces)
        #expect(answer.alone.map { " (\($0))" } == answer.text)
    }
}

@Suite(.serialized)
struct InlineAnswer082InPlaceAcceptanceTests {
    typealias Session = InlineAnswer082Session

    static let sums: [(typed: String, ghost: String, replaced: String, added: String)] = [
        ("3+5=", "→ 8", "8", "3+5=8"), ("一共 3+5=", "→ 8", "一共 8", "一共 3+5=8"), ("23 * 17 =", "→ 391", "391", "23 * 17 = 391"),
        ("The total is 12.5*4=", "→ 50", "The total is 50", "The total is 12.5*4=50"),
        ("总价是23*17=", "→ 391", "总价是391", "总价是23*17=391"), ("（1+2）×3=", "→ 9", "9", "（1+2）×3=9"),
        ("first line\n6*7=", "→ 42", "first line\n42", "first line\n6*7=42"), ("一共😀 3+5=", "→ 8", "一共😀 8", "一共😀 3+5=8"),
    ]

    @Test(arguments: sums)
    func tabPutsASumInItsPlaceAndShiftTabAfterIt(_ typed: String, _ ghost: String, _ replaced: String, _ added: String) async {
        await withInterfaceLanguage("en") {
            for (key, document) in [(FakeHost.tab, replaced), (Session.shiftTab, added)] {
                let r = Session.rig()
                Session.shows(r, typed, ghost)
                Session.takes(r, key, leaving: document)
            }
        }
    }

    static let others: [(typed: String, ghost: String, added: String, replaced: String)] = [
        ("5英里", "（8 公里）", "5英里（8 公里）", "8 公里"), ("我跑了 5 miles", "（8 公里）", "我跑了 5 miles（8 公里）", "我跑了 8 公里"),
        ("We ran 5 miles", " (8 km)", "We ran 5 miles (8 km)", "We ran 8 km"),
        ("Call at 3pm UTC", " (11:00 PM in Beijing)", "Call at 3pm UTC (11:00 PM in Beijing)", "Call at 11:00 PM in Beijing"),
        ("created at 1766448000", " (2025-12-23 08:00)", "created at 1766448000 (2025-12-23 08:00)", "created at 2025-12-23 08:00"),
        ("399 打八折", " = 319.2", "399 打八折 = 319.2", "319.2"), ("15% of 230", " = 34.5", "15% of 230 = 34.5", "34.5"),
        ("一共 480 三个人分", "，每人 160", "一共 480 三个人分，每人 160", "一共 每人 160"),
        ("9:30 到 11:15", "（1 小时 45 分钟）", "9:30 到 11:15（1 小时 45 分钟）", "1 小时 45 分钟"),
        ("9am to 5pm", " (8 h)", "9am to 5pm (8 h)", "8 h"),
    ]

    @Test(arguments: others)
    func tabAddsEveryOtherAndShiftTabPutsItInItsPlace(_ typed: String, _ ghost: String, _ added: String, _ replaced: String) async {
        await withInterfaceLanguage("en") {
            for (key, document) in [(FakeHost.tab, added), (Session.shiftTab, replaced)] {
                let r = Session.rig()
                Session.shows(r, typed, ghost)
                Session.takes(r, key, leaving: document)
            }
        }
    }

    @Test(arguments: [false, true])
    func typedKeyByKeyItIsTheSame(_ readsWhatIsWanted: Bool) async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.readsWhatIsWanted = readsWhatIsWanted
            r.host.type("3+5=")
            #expect(r.host.ghost == "→ 8")
            r.clock.advance(0.5)
            Session.takes(r, FakeHost.tab, leaving: "8")
            r.host.type("+1=")
            #expect(r.host.ghost == "→ 9", "what was put in counts as the text before the caret")
            r.clock.advance(0.5)
            Session.takes(r, FakeHost.tab, leaving: "9")
        }
    }

    @Test func theLinesAfterTheCaretStay() async {
        await withInterfaceLanguage("en") {
            for (key, document) in [(FakeHost.tab, "8\napples"), (Session.shiftTab, "3+5=8\napples")] {
                let r = Session.rig()
                r.host.document = "3+5\napples"
                r.host.caretOffset = 3
                r.host.type("=")
                #expect(r.host.ghost == "→ 8")
                r.clock.advance(0.5)
                Session.takes(r, key, leaving: document)
            }
        }
    }

    @Test(arguments: ["3+5=", "5英里", "my email is"])
    func eitherKeyRightAsItAppearsIsTheApps(_ typed: String) async {
        await withInterfaceLanguage("en") {
            for key in [FakeHost.tab, Session.shiftTab] {
                let r = Session.rig { $0.accountMail = { InlineAnswer082.mail } }
                r.host.type(typed)
                #expect(r.host.ghost != nil)
                r.clock.advance(0.05)
                Session.leavesToTheApp(r, key)
                #expect(r.host.document == typed)
            }
        }
    }

    @Test func shiftTabIsTheAnswersOnceThe120MillisecondsArePast() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type("5英里")
            r.clock.advance(0.13)
            Session.takes(r, Session.shiftTab, leaving: "8 公里")
        }
    }

    @Test func anAnswerWithNoOtherWayLeavesShiftTabToTheApp() async {
        await withInterfaceLanguage("en") {
            for typed in ["my email is", "我的邮箱是", "3200 元，大写："] {
                let r = Session.rig { $0.accountMail = { InlineAnswer082.mail } }
                r.host.type(typed)
                #expect(r.host.ghost != nil, "\(typed)")
                r.clock.advance(0.5)
                Session.leavesToTheApp(r, Session.shiftTab)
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

    @Test func theTextBeforeTheCaretHasChangedSoItIsAdded() async {
        await withInterfaceLanguage("en") {
            for (typed, ghost, now, key, document) in [
                ("3+5=", "→ 8", "3+6=", FakeHost.tab, "3+6=8"), ("5英里", "（8 公里）", "6英里", Session.shiftTab, "6英里（8 公里）"),
            ] {
                let r = Session.rig()
                Session.shows(r, typed, ghost)
                r.host.document = now
                Session.takes(r, key, leaving: document)
            }
        }
    }
}

@Suite(.serialized)
struct InlineAnswer082NoCaretAcceptanceTests {
    typealias Session = InlineAnswer082Session

    static func told(_ r: Session.Rig, text: Bool) -> FieldContext {
        text ? FieldContext(read: [.secure, .text], text: FieldText(before: r.host.document, after: "")) : FieldContext(read: [.secure])
    }

    static func type(_ typed: String, tellsText: Bool, _ r: Session.Rig) {
        r.host.reading = FakeHost.FieldReads(context: { told(r, text: tellsText) }, text: { _ in nil })
        r.host.press(FakeHost.enter, with: told(r, text: tellsText))
        for character in typed {
            r.host.press(KeyEvent(keyCode: 0, characters: String(character)), with: told(r, text: tellsText))
        }
        r.clock.advance(0.5)
    }

    @Test(arguments: [false, true])
    func tabAddsWithNoArrow(_ tellsText: Bool) async {
        await withInterfaceLanguage("en") {
            for (typed, ghost) in [("3+5=", "8"), ("5英里", "（8 公里）")] {
                let r = Session.rig()
                Self.type(typed, tellsText: tellsText, r)
                #expect(r.host.ghost == ghost, "\(typed)")
                #expect(r.host.press(FakeHost.tab, with: Self.told(r, text: tellsText)))
                #expect(r.host.document == typed + ghost && r.host.ghost == nil)
            }
        }
    }

    @Test(arguments: [false, true])
    func shiftTabIsTheApps(_ tellsText: Bool) async {
        await withInterfaceLanguage("en") {
            for typed in ["3+5=", "5英里"] {
                let r = Session.rig()
                Self.type(typed, tellsText: tellsText, r)
                #expect(r.host.ghost != nil, "\(typed)")
                #expect(!r.host.press(Session.shiftTab, with: Self.told(r, text: tellsText)))
                #expect(r.host.document == typed)
            }
        }
    }
}

@Suite(.serialized)
struct InlineAnswer082TakenAcceptanceTests {
    typealias Session = InlineAnswer082Session
    typealias Before = InlineAnswer079Session

    static func nineNotTaken(_ r: Session.Rig) {
        for number in 1...9 { #expect(Before.notTaken(r, "\(number)+1=") != nil, "\(number) of nine") }
    }

    @Test func commandZRightAfterEitherKeyIsTheAppsAndItIsNotTaken() async {
        await withInterfaceLanguage("en") {
            for (key, document) in [(FakeHost.tab, "21"), (Session.shiftTab, "20+1=21")] {
                let r = Session.rig()
                Self.nineNotTaken(r)
                Session.shows(r, "20+1=", "→ 21")
                Session.takes(r, key, leaving: document)
                r.clock.advance(1)
                #expect(!r.host.press(Before.undo), "the app undoes it")
                #expect(Before.notTaken(r, "30+1=") == nil, "ten in a row not taken")
            }
        }
    }

    @Test func shiftTabCountsAsTakenToo() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            Self.nineNotTaken(r)
            Session.shows(r, "20+1=", "→ 21")
            Session.takes(r, Session.shiftTab, leaving: "20+1=21")
            Self.nineNotTaken(r)
            #expect(Before.notTaken(r, "50+1=") == "→ 51", "nine since the one taken")
            #expect(Before.notTaken(r, "60+1=") == nil)
        }
    }

    @Test func aNewKindStopsAfterTenNotTakenAndTheOthersGoOn() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            for number in 1...10 { #expect(Before.notTaken(r, "\(number)00 打八折") == " = \(number * 80)") }
            #expect(Before.notTaken(r, "1100 打八折") == nil)
            #expect(Before.notTaken(r, "3+5=") == "→ 8")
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
