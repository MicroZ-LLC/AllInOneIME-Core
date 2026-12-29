import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite struct InlineAnswer082LinkAcceptanceTests {
    typealias Answers = InlineAnswer082

    static func item(_ text: String, minutesAgo: Double) -> ClipboardHistoryItem {
        ClipboardHistoryItem(text: text, copiedAt: Answers.tuesday - minutesAgo * 60)
    }

    static func recent(_ items: ClipboardHistoryItem...) -> String? { InlineAnswer.recentLink(in: items, now: Answers.tuesday) }

    @Test(arguments: [
        "链接：", "链接:", "链接是", "网址：", "网址:", "网址是", "看这里：", "看这里:", "在这里：", "在这里:", "鏈接：", "鏈接:", "鏈接是", "連結：", "連結:",
        "連結是", "網址：", "網址:", "網址是", "看這裡：", "看這裡:", "在這裡：", "在這裡:", "会议链接：", "文档在这里：", "first line\n链接：",
    ])
    func rightAfterTheChineseWords(_ before: String) {
        for ui in ["en", "zh-Hans", "zh-Hant"] {
            Answers.expect(before, .link, Answers.link, alone: nil, Answers.knowingAll(ui: ui))
        }
    }

    @Test(arguments: ["link:", "Meeting link:", "here's the link:", "Here's the link:", "Hi, here's the link:"])
    func afterTheEnglishWordsWithASpace(_ before: String) {
        Answers.expect(before, .link, " " + Answers.link, alone: nil)
    }

    @Test(arguments: ["链接：", "网址是", "在这里：", "link:", "here's the link:"])
    func nothingWithNoLinkCopied(_ before: String) {
        #expect(Answers.answer(before, Answers.setting(rates: Answers.rates(), mail: Answers.mail)) == nil)
    }

    @Test(arguments: [
        "链接", "链接在哪", "这个链接打不开", "请看这里", "我在这里", "在这里等我", "网址", "地址：", "备注：", "link", "the link", "Open the link",
        "blink:", "linked:", "note:", "https://example.com/link", "<a href=",
    ])
    func nothingAfterOtherWords(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test func nothingBeforeOtherText() {
        Answers.nothingInAnySetting("链接：", after: "https://example.com")
        Answers.nothingInAnySetting("link:", after: " to follow")
    }

    @Test(arguments: [
        "https://example.com", "http://example.com/a", "https://example.com/a/plan?id=7&b=%20c#top", "https://example.com/@chen/posts",
        "https://example.com/?to=a@example.com", "https://example.com:8443/x", "http://localhost:3000/",
    ])
    func oneAddressAndNothingElseIsALink(_ text: String) {
        #expect(Self.recent(Self.item(text, minutesAgo: 1)) == text)
        #expect(Self.recent(Self.item("  \(text) \n", minutesAgo: 1)) == text, "the spaces around it are cut")
    }

    @Test(arguments: [
        "", "hello", "example.com", "www.example.com", "ftp://example.com/a", "file:///etc/hosts", "mailto:a@example.com", "javascript:alert(1)",
        "https://", "see https://example.com", "https://example.com is down", "https://example.com https://example.org",
        "https://example.com\nhttps://example.org", "https://chen:EXAMPLE@example.com/a", "https://chen@example.com/a",
    ])
    func anythingElseIsNot(_ text: String) { #expect(Self.recent(Self.item(text, minutesAgo: 1)) == nil) }

    @Test func theNewestLinkWhateverWasCopiedLater() {
        let picture = ClipboardHistoryImage(id: "a", width: 1, height: 1, bytes: 1)
        let items = [
            ClipboardHistoryItem(image: picture, copiedAt: Answers.tuesday - 30), Self.item("some words", minutesAgo: 2),
            Self.item("https://example.com/new", minutesAgo: 5), Self.item("https://example.com/old", minutesAgo: 9),
        ]
        #expect(InlineAnswer.recentLink(in: items, now: Answers.tuesday) == "https://example.com/new")
        #expect(InlineAnswer.recentLink(in: [], now: Answers.tuesday) == nil)
    }

    @Test func copiedInTheLast30Minutes() {
        #expect(Self.recent(Self.item("https://example.com", minutesAgo: 29.9)) == "https://example.com")
        #expect(Self.recent(Self.item("https://example.com", minutesAgo: 30.1)) == nil)
        #expect(Self.recent(Self.item("words", minutesAgo: 1), Self.item("https://example.com", minutesAgo: 31)) == nil)
    }

    @Test func of2000CharactersAtMost() {
        let start = "https://example.com/", longest = start + String(repeating: "a", count: 2000 - start.count)
        #expect(Self.recent(Self.item(longest, minutesAgo: 1)) == longest)
        #expect(Self.recent(Self.item(longest + "a", minutesAgo: 1)) == nil)
    }
}

@Suite(.serialized)
struct InlineAnswer082LinkSessionAcceptanceTests {
    typealias Session = InlineAnswer082Session

    static func rig(_ settings: Session.Settings = Session.Settings()) -> Session.Rig {
        let r = Session.rig(settings), now = Date()
        r.host.keepClipboardHistory()
        r.host.clipboardNow = now
        r.host.clipboardHistory = [
            ClipboardHistoryItem(text: "some words", copiedAt: now - 60), ClipboardHistoryItem(text: InlineAnswer082.link, copiedAt: now - 120),
        ]
        return r
    }

    @Test(arguments: [("链接：", "链接："), ("here's the link:", "here's the link: ")])
    func tabPutsInTheLinkCopiedLast(_ typed: String, _ before: String) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig()
            r.host.type(typed)
            #expect(r.host.ghost == String(before.dropFirst(typed.count)) + InlineAnswer082.link)
            r.clock.advance(0.5)
            Session.takes(r, FakeHost.tab, leaving: before + InlineAnswer082.link)
        }
    }

    @Test func shiftTabIsTheApps() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig()
            Session.shows(r, "链接：", InlineAnswer082.link)
            Session.leavesToTheApp(r, Session.shiftTab)
        }
    }

    @Test func nothingWhenTheHistoryIsOff() async {
        await withInterfaceLanguage("en") {
            let settings = Session.Settings()
            settings.config.clipboardHistory = false
            Session.shows(Self.rig(settings), "链接：", nil)
            let unavailable = Self.rig()
            unavailable.host.clipboardHistoryState = .unavailable
            Session.shows(unavailable, "链接：", nil)
        }
    }

    @Test func theHistoryIsReadOnlyAfterOneOfThePhrases() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig(), reads = Locked(initialState: 0), kept = r.host.clipboardHistory
            r.host.session.services.clipboardHistory.items = {
                reads.withLock { $0 += 1 }
                return kept
            }
            for typed in ["他是", "Note:", "我们说：", "Hello there", "3+5=", "300 USD", "我的邮箱是"] {
                r.host.document = ""
                r.host.focus()
                r.host.type(typed)
                r.pauseEnds()
                #expect(reads.withLock { $0 } == 0, "\(typed)")
            }
            Session.shows(r, "链接：", InlineAnswer082.link)
            #expect(reads.withLock { $0 } > 0)
        }
    }

    @Test func nothingWithNoLinkInTheHistory() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig()
            r.host.clipboardHistory.removeLast()
            Session.shows(r, "链接：", nil)
        }
    }
}
