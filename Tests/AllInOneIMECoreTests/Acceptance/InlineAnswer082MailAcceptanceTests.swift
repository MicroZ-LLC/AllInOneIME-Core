import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite struct InlineAnswer082MailAcceptanceTests {
    typealias Answers = InlineAnswer082

    @Test(arguments: [
        "我的邮箱是", "我的邮箱：", "我的邮箱地址是", "我的邮箱地址：", "我的email是", "我的Email是", "我的EMAIL是", "我的郵箱是", "我的郵箱：",
        "我的郵箱地址是", "我的郵箱地址：", "我的信箱是", "我的信箱：", "我的信箱地址是", "我的信箱地址：", "你好，我的邮箱是", "有事请写信，我的邮箱：",
        "first line\n我的邮箱是",
    ])
    func addedAfterTheChineseWords(_ before: String) {
        for ui in ["en", "zh-Hans", "zh-Hant"] {
            Answers.expect(before, .mail, Answers.mail, alone: nil, Answers.knowingAll(ui: ui))
        }
    }

    @Test(arguments: ["my email is", "My email is", "my email address is", "Sure, my email address is", "Hi, I'm Chen and my email is"])
    func addedAfterTheEnglishWordsWithASpace(_ before: String) {
        Answers.expect(before, .mail, " " + Answers.mail, alone: nil)
    }

    @Test(arguments: ["我的邮箱", "我的郵箱", "我的信箱", "你好\n我的邮箱"])
    func inThePlaceOfTheBareWords(_ before: String) throws {
        let answer = try #require(Answers.answer(before))
        #expect(answer.kind == .mail && answer.replaces && answer.alone == Answers.mail)
        #expect(answer.text.hasSuffix(Answers.mail))
    }

    @Test(arguments: ["我的邮箱是", "我的邮箱：", "我的邮箱", "我的email是", "my email is", "my email address is"])
    func nothingWhenNotSignedIn(_ before: String) {
        #expect(Answers.answer(before, Answers.setting(rates: Answers.rates(), link: Answers.link)) == nil)
    }

    @Test(arguments: [
        "你的邮箱是", "她的邮箱是", "他的邮箱：", "公司的邮箱地址是", "她说我的邮箱满了", "我的邮箱满了", "请发到我的邮箱", "这是我的邮箱", "我的邮箱是什么",
        "邮箱是", "邮箱", "我的地址是", "is my email", "This is my email", "my email", "your email is", "her email address is",
        "my email is full", "my emails is", "my name is", "the email is",
    ])
    func nothingAfterOtherWords(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test func nothingBeforeOtherText() {
        Answers.nothingInAnySetting("我的邮箱是", after: " chen@example.com")
        Answers.nothingInAnySetting("my email is", after: " full")
        Answers.nothingInAnySetting("我的邮箱", after: "满了")
    }
}

@Suite(.serialized)
struct InlineAnswer082MailSessionAcceptanceTests {
    typealias Session = InlineAnswer082Session

    @Test(arguments: [
        ("我的邮箱", "→ chen@example.com", "chen@example.com"), ("我的邮箱是", "chen@example.com", "我的邮箱是chen@example.com"),
        ("my email is", " chen@example.com", "my email is chen@example.com"),
    ])
    func tabPutsInTheSignInsEmail(_ typed: String, _ ghost: String, _ document: String) async {
        await withInterfaceLanguage("en") {
            let r = Session.rig { $0.accountMail = { InlineAnswer082.mail } }
            r.host.type(typed)
            #expect(r.host.ghost == ghost)
            r.clock.advance(0.5)
            Session.takes(r, FakeHost.tab, leaving: document)
            #expect(r.model.requests.isEmpty)
        }
    }

    @Test(arguments: ["  我的邮箱", "你好\n  我的邮箱"])
    func spacesBeforeTheBareWordsStay(_ typed: String) async {
        await withInterfaceLanguage("en") {
            let r = Session.rig { $0.accountMail = { InlineAnswer082.mail } }
            Session.shows(r, typed, "→ chen@example.com")
            Session.takes(r, FakeHost.tab, leaving: typed.replacingOccurrences(of: "我的邮箱", with: InlineAnswer082.mail))
        }
    }

    @Test func nothingWhenNotSignedIn() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig { $0.accountMail = { nil } }
            for typed in ["我的邮箱", "我的邮箱是", "my email is"] { Session.shows(r, typed, nil) }
        }
    }
}
