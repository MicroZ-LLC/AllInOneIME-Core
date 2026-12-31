import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct InlineAnswerAfterASpaceAcceptanceTests {
    typealias Session = InlineAnswer082Session
    typealias Added = InlineAnswer082AddedAcceptanceTests
    typealias Rates = InlineAnswer082CurrencyRatesAcceptanceTests

    static let spaces = [" ", "\u{A0}", "\u{3000}"]

    static let answers: [(typed: String, ghost: String, kept: String)] = [
        ("3+5=", "8", "8"), ("23 * 17 =", " 391", "391"), ("一共 3+5=", "8", "8"), ("first line\n6*7=", "42", "42"),
        ("5 miles", " (8 km)", "(8 km)"), ("5英里", "（8 公里）", "（8 公里）"),
        ("Call at 3pm UTC", " (11:00 PM in Beijing)", "(11:00 PM in Beijing)"),
        ("created at 1766448000", " (2025-12-23 08:00)", "(2025-12-23 08:00)"),
        ("15% of 230", " = 34.5", "= 34.5"), ("399 打八折", " = 319.2", "= 319.2"), ("一共 480 三个人分", "，每人 160", "，每人 160"),
        ("9am to 5pm", " (8 h)", "(8 h)"), ("9:30 到 11:15", "（1 小时 45 分钟）", "（1 小时 45 分钟）"),
        ("3200 元，大写：", "叁仟贰佰元整", "叁仟贰佰元整"),
        ("my email is", " chen@example.com", "chen@example.com"), ("我的邮箱是", "chen@example.com", "chen@example.com"),
    ]

    static func oneSpaceKeeps(_ r: Session.Rig, _ typed: String, _ ghost: String, as kept: String, space: String = " ") {
        Session.shows(r, typed, ghost)
        r.host.type(space)
        #expect(r.host.ghost == kept, "\((typed + space).debugDescription)")
        r.clock.advance(0.5)
        Added.tabOnlyAdds(r, typed + space, kept)
    }

    static func takesItDown(_ r: Session.Rig, _ typed: String, _ more: String) {
        r.host.type(more)
        #expect(r.host.ghost == nil, "\((typed + more).debugDescription)")
        r.clock.advance(0.5)
        Session.leavesToTheApp(r, FakeHost.tab)
        #expect(r.host.document == typed + more)
    }

    @Test(arguments: answers)
    func oneSpaceKeepsTheAnswerWithoutItsOwn(_ typed: String, _ ghost: String, _ kept: String) async {
        await withInterfaceLanguage("en") {
            for space in Self.spaces { Self.oneSpaceKeeps(Added.rig(), typed, ghost, as: kept, space: space) }
        }
    }

    @Test(arguments: [
        ("300 USD to TWD", " (≈ NT$9,588)", "(≈ NT$9,588)"), ("机票 300 USD", "（约 2012 元）", "（约 2012 元）"), ("300 EUR", nil, nil),
    ] as [(String, String?, String?)])
    func anAmountInACurrencyToo(_ typed: String, _ ghost: String?, _ kept: String?) async throws {
        try await withInterfaceLanguage("en") {
            let bank = Rates.Bank(), store = bank.store(), r = Rates.rig(bank, store)
            Rates.ratesCome(r, bank, store)
            Rates.typeAnew(r, typed)
            let shown = try #require(r.host.ghost, "\(typed)")
            #expect(ghost == nil || shown == ghost)
            Self.oneSpaceKeeps(r, typed, shown, as: kept ?? String(shown.trimmingPrefix(" ")))
        }
    }

    @Test(arguments: [("链接：", InlineAnswer082.link), ("link:", " " + InlineAnswer082.link)])
    func aLinkToo(_ typed: String, _ ghost: String) async {
        await withInterfaceLanguage("en") {
            Self.oneSpaceKeeps(InlineAnswer082LinkSessionAcceptanceTests.rig(), typed, ghost, as: InlineAnswer082.link)
        }
    }

    @Test(arguments: ["我们3天后", "See you in 3 days"])
    func aDateToo(_ typed: String) async throws {
        try await withInterfaceLanguage("en") {
            let r = Added.rig()
            r.host.type(typed)
            let ghost = try #require(r.host.ghost, "\(typed)")
            Self.oneSpaceKeeps(r, typed, ghost, as: String(ghost.trimmingPrefix(" ")))
        }
    }

    @Test(arguments: [false, true])
    func alsoWhereTheAppDoesNotTellTheCaret(_ tellsText: Bool) async {
        await withInterfaceLanguage("en") {
            for (typed, kept) in [("3+5= ", "8"), ("23 * 17 = ", "391"), ("5英里 ", "（8 公里）"), ("9am to 5pm ", "(8 h)")] {
                let r = Added.rig()
                InlineAnswer082NoCaretAcceptanceTests.type(typed, tellsText: tellsText, r)
                #expect(r.host.ghost == kept, "\(typed.debugDescription)")
                Added.tabOnlyAdds(r, typed, kept, in: InlineAnswer082NoCaretAcceptanceTests.told(r, text: tellsText))
            }
        }
    }

    @Test(arguments: answers)
    func aSecondSpaceOrAnotherCharacterTakesItDown(_ typed: String, _ ghost: String, _ kept: String) async {
        await withInterfaceLanguage("en") {
            for more in [" ", "\u{A0}", "\u{3000}", "x"] {
                let r = Added.rig()
                Session.shows(r, typed, ghost)
                r.host.type(" ")
                #expect(r.host.ghost == kept, "\(typed)")
                Self.takesItDown(r, typed + " ", more)
            }
        }
    }

    @Test(arguments: answers)
    func oneWavedAwayDoesNotComeBackAfterTheSpace(_ typed: String, _ ghost: String, _ kept: String) async {
        await withInterfaceLanguage("en") {
            for space in Self.spaces {
                let r = Added.rig()
                Session.shows(r, typed, ghost)
                #expect(r.host.press(FakeHost.escape) && r.host.ghost == nil && r.host.document == typed)
                Self.takesItDown(r, typed, space)
            }
        }
    }

    @Test func escapeAfterTheSpaceWavesItAway() async {
        await withInterfaceLanguage("en") {
            let r = Added.rig()
            Session.shows(r, "3+5=", "8")
            r.host.type(" ")
            #expect(r.host.ghost == "8")
            #expect(r.host.press(FakeHost.escape) && r.host.ghost == nil && r.host.document == "3+5= ")
            r.clock.advance(0.5)
            Session.leavesToTheApp(r, FakeHost.tab)
        }
    }

    @Test(arguments: ["离春节还有", "離春節還有", "离6月1日还有", "离父亲节还有", "days until Christmas", "how many days until Halloween"])
    func theDaysLeftUntilADateGiveNothingBeforeOrAfterASpace(_ typed: String) async {
        await withInterfaceLanguage("en") {
            for space in Self.spaces {
                let r = Added.rig()
                Session.shows(r, typed, nil)
                Self.takesItDown(r, typed, space)
            }
        }
    }

    @Test(arguments: spaces)
    func theBareWordsForTheEmailGiveNothingAfterASpace(_ space: String) async {
        await withInterfaceLanguage("en") {
            let r = Added.rig()
            Session.shows(r, "我的邮箱", "：chen@example.com")
            Self.takesItDown(r, "我的邮箱", space)
        }
    }
}
